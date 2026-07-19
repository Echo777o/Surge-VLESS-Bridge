# encoding: UTF-8

path, max_bytes_arg, backups_arg, mode = ARGV
abort "usage: log_writer.rb PATH MAX_BYTES BACKUPS" unless backups_arg

max_bytes = Integer(max_bytes_arg, 10)
backups = Integer(backups_arg, 10)
abort "invalid log rotation settings" unless max_bytes.positive? && backups.positive?
error_only = mode == "error-only"

File.umask(0o077)

def shift_backups(path, backups)
  File.delete("#{path}.#{backups}") if File.exist?("#{path}.#{backups}")
  (backups - 1).downto(1) do |index|
    source = "#{path}.#{index}"
    File.rename(source, "#{path}.#{index + 1}") if File.exist?(source)
  end
end

def normalize_existing(path, max_bytes, backups)
  return unless File.file?(path) && File.size(path) >= max_bytes

  shift_backups(path, backups)
  File.open(path, "rb") do |input|
    input.seek(-[File.size(path), max_bytes].min, IO::SEEK_END)
    File.open("#{path}.1.new", "wb", 0o600) { |output| IO.copy_stream(input, output) }
  end
  File.rename("#{path}.1.new", "#{path}.1")
  File.open(path, "wb", 0o600) {}
end

begin
  directory = File.dirname(path)
  Dir.mkdir(directory, 0o700) unless Dir.exist?(directory)
  normalize_existing(path, max_bytes, backups)

  output = File.open(path, "ab", 0o600)
  current_size = output.size

  loop do
    chunk = error_only ? STDIN.gets : STDIN.readpartial(16 * 1024)
    raise EOFError unless chunk
    if error_only
      next unless chunk.match?(/level=(?:"error"|error\b)|\b(?:error|fatal|panic)\b/i)
    end
    offset = 0
    while offset < chunk.bytesize
      if current_size >= max_bytes
        output.close
        shift_backups(path, backups)
        File.rename(path, "#{path}.1") if File.exist?(path)
        output = File.open(path, "ab", 0o600)
        current_size = 0
      end

      writable = [max_bytes - current_size, chunk.bytesize - offset].min
      output.write(chunk.byteslice(offset, writable))
      output.flush
      current_size += writable
      offset += writable
    end
  end
rescue EOFError
  output.close if output && !output.closed?
rescue StandardError
  output.close if output && !output.closed?
  IO.copy_stream(STDIN, File.open(File::NULL, "wb")) rescue nil
end
