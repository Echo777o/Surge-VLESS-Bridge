# encoding: UTF-8

require "yaml"

Encoding.default_external = Encoding::UTF_8
Encoding.default_internal = Encoding::UTF_8

source_path, mapping_path, output_path, controller_socket = ARGV
abort "usage: generate_mihomo.rb SOURCE_YAML MAPPING_TSV OUTPUT_YAML" unless output_path

mappings = File.readlines(mapping_path, chomp: true, encoding: "UTF-8").each_with_object([]) do |line, entries|
  next if line.empty? || line.start_with?("#")

  id, source_name, surge_name, local_port, address = line.split("\t", -1)
  abort "invalid mapping line: #{line}" if [id, source_name, surge_name, local_port].any?(&:nil?)

  entries << {
    "id" => id,
    "source_name" => source_name,
    "surge_name" => surge_name,
    "local_port" => Integer(local_port, 10),
    "address" => address
  }
end

abort "mapping is empty" if mappings.empty?
abort "duplicate mapping id" unless mappings.map { |entry| entry["id"] }.uniq.length == mappings.length
abort "duplicate local port" unless mappings.map { |entry| entry["local_port"] }.uniq.length == mappings.length

source = YAML.safe_load(File.read(source_path, encoding: "UTF-8"), aliases: true)
source_proxies = source.fetch("proxies")
supported_proxy_types = %w[vless mieru].freeze

selected_proxies = mappings.map do |mapping|
  proxy = source_proxies.find { |candidate| candidate["name"] == mapping["source_name"] }
  abort "missing Bridge node: #{mapping["source_name"]}" unless proxy
  proxy_type = proxy["type"].to_s.downcase
  abort "unsupported Bridge node type #{proxy_type.inspect}: #{mapping["source_name"]}" unless supported_proxy_types.include?(proxy_type)

  proxy = Marshal.load(Marshal.dump(proxy))
  proxy["udp"] = true
  proxy
end

listeners = mappings.map do |mapping|
  {
    "name" => "surge-#{mapping["id"]}",
    "type" => "socks",
    "listen" => "127.0.0.1",
    "port" => mapping["local_port"],
    "udp" => true,
    "proxy" => mapping["source_name"]
  }
end

runtime = {
  "allow-lan" => false,
  "mode" => "rule",
  "log-level" => "error",
  "ipv6" => false,
  "listeners" => listeners,
  "proxies" => selected_proxies,
  "rules" => ["MATCH,DIRECT"]
}

runtime["external-controller-unix"] = controller_socket unless controller_socket.to_s.empty?

File.write(output_path, YAML.dump(runtime), mode: "w:UTF-8")
