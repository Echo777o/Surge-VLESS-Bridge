# encoding: UTF-8

require "yaml"

source, mapping, generated = ARGV
abort "missing arguments" unless generated
controller_socket = "#{generated}.sock"

system("/usr/bin/ruby", File.expand_path("../lib/generate_mihomo.rb", __dir__), source, mapping, generated, controller_socket) || abort("generator failed")

config = YAML.safe_load(File.read(generated, encoding: "UTF-8"), aliases: true)
listeners = config.fetch("listeners")
proxies = config.fetch("proxies")

abort "expected nine listeners" unless listeners.length == 9
abort "expected nine proxies" unless proxies.length == 9
abort "listener ports are not unique" unless listeners.map { |entry| entry["port"] }.uniq.length == 9
abort "listener is not loopback-only" unless listeners.all? { |entry| entry["listen"] == "127.0.0.1" }
abort "listener UDP is disabled" unless listeners.all? { |entry| entry["udp"] == true }
abort "proxy UDP is disabled" unless proxies.all? { |entry| entry["udp"] == true }
abort "controller socket is missing" unless config["external-controller-unix"] == controller_socket

puts "generator validation passed"
