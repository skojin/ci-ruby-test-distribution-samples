#!/usr/bin/env ruby
# :nocov:

# Usage: bin/sliced-rspec.rb [index] [total] [--dry-run] [--stdin] [rspec_options...]
#        bin/sliced-rspec.rb 1 3
#        bin/sliced-rspec.rb --zero-ci-index 0 3      # 0-based index (converted to 1-based)
#        CI_NODE_INDEX=1 CI_NODE_TOTAL=3 bin/sliced-rspec.rb
#        find spec -name "*_spec.rb" | bin/sliced-rspec.rb 1 3 --stdin
#
# As RSpec formatter (reports timings to server):
#        rspec --require ./bin/sliced-rspec.rb --format TestDistributorFormatter
#
# Environment variables:
#   TEST_DISTRIBUTOR_URL   - server URL (e.g. http://host:3000)
#   TEST_DISTRIBUTOR_TOKEN - API key for Authorization: Bearer header
#   CI_NODE_INDEX          - slice index (1-based), alternative to positional arg
#   CI_NODE_TOTAL          - total slices, alternative to positional arg
#   CI_RUN_ID              - unique run identifier

require 'net/http'
require 'json'
require 'uri'
require 'zlib'
require 'stringio'

DISTRIBUTOR_URL = ENV.fetch('TEST_DISTRIBUTOR_URL', 'http://localhost:3000')
DISTRIBUTOR_TOKEN = ENV.fetch('TEST_DISTRIBUTOR_TOKEN', 'secret123')

def gzip(data)
  sio = StringIO.new
  sio.binmode
  gz = Zlib::GzipWriter.new(sio)
  gz.write(data)
  gz.close
  sio.string
end

# --- RSpec Formatter (loaded when required by rspec) ---

if defined?(RSpec)
  class TestDistributorFormatter
    RSpec::Core::Formatters.register self, :example_group_started, :example_group_finished, :example_failed, :close

    def initialize(output)
      abort "TestDistributorFormatter: CI_RUN_ID is not set" unless ENV['CI_RUN_ID']
      abort "TestDistributorFormatter: CI_NODE_INDEX is not set" unless ENV['CI_NODE_INDEX']
      @output = output
      @timings = {}
      @file_starts = {}
      @failed_files = Set.new
    end

    def example_group_started(notification)
      group = notification.group
      return if group.metadata[:parent_example_group]

      file_path = group.metadata[:file_path]
      @file_starts[file_path] ||= Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end

    def example_group_finished(notification)
      group = notification.group
      return if group.metadata[:parent_example_group]

      file_path = group.metadata[:file_path]
      return unless @file_starts[file_path]

      duration_ms = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - @file_starts[file_path]) * 1000).to_i
      @timings[file_path] = duration_ms
    end

    def example_failed(notification)
      @failed_files << failed_file_path(notification.example)
    end

    def close(_notification)
      report_timings
    end

    private

    # Path for API `failed_files` must match a file in the slice. For examples defined in
    # `shared_examples`, `metadata[:file_path]` is often the shared file (e.g. *_shared_examples.rb),
    # which is not on the runner's file list. Prefer `rerun_file_path`, then the top-level example
    # group's `file_path` — both refer to the including *_spec.rb.
    def failed_file_path(example)
      metadata_path = example.metadata[:file_path]
      rerun_file_path = example.metadata[:rerun_file_path]
      top_level_group = example.example_group.parent_groups.last
      top_level_path = top_level_group ? top_level_group.metadata[:file_path] : nil

      if rerun_file_path && !rerun_file_path.empty?
        return rerun_file_path
      end

      top_level_path || metadata_path
    end

    def report_timings
      return if @timings.empty?

      slice_index = ENV['CI_NODE_INDEX']
      run_id = ENV['CI_RUN_ID']
      uri = URI("#{DISTRIBUTOR_URL}/api/timings?slice=#{slice_index}.#{ENV['CI_NODE_TOTAL']}&run_id=#{run_id}")

      begin
        http = Net::HTTP.new(uri.host, uri.port)
        http.use_ssl = uri.scheme == 'https'
        http.open_timeout = 5
        http.read_timeout = 5

        payload = {
          timings: @timings,
          run_id: run_id,
          slice_index: slice_index.to_i,
          failed_files: @failed_files.to_a
        }

        request = Net::HTTP::Post.new(uri.path)
        request['Content-Type'] = 'application/json'
        request['Content-Encoding'] = 'gzip'
        request['Authorization'] = "Bearer #{DISTRIBUTOR_TOKEN}"
        request.body = gzip(JSON.generate(payload))

        response = http.request(request)

        if response.is_a?(Net::HTTPSuccess)
          total_sec = @timings.values.sum / 1000
          @output.puts "\nTimings reported: #{@timings.size} files #{total_sec / 60}m#{total_sec % 60}s"
        else
          @output.puts "\nFailed to report timings: #{response.code} - #{response.body}"
        end
      rescue StandardError => e
        @output.puts "\nFailed to report timings: #{e.message}"
      end
    end
  end
end

# --- CLI (runs when executed directly) ---

return unless __FILE__ == $0

dry_run = ARGV.delete('--dry-run')
read_stdin = ARGV.delete('--stdin')
zero_ci_index = ARGV.delete('--zero-ci-index')

# Positional args take priority, then env vars
if ARGV.length >= 2 && ARGV[0] =~ /^\d+$/ && ARGV[1] =~ /^\d+$/
  ENV['CI_NODE_INDEX'] = ARGV.shift
  ENV['CI_NODE_TOTAL'] = ARGV.shift
elsif !ENV['CI_NODE_INDEX'] || !ENV['CI_NODE_TOTAL']
  warn "Usage: bin/sliced-rspec [index] [total] [--dry-run] [rspec_options...]"
  warn "       or set CI_NODE_INDEX and CI_NODE_TOTAL env vars"
  exit 1
end
slice_index = ENV['CI_NODE_INDEX'].to_i
slice_total = ENV['CI_NODE_TOTAL'].to_i
ENV['CI_NODE_INDEX'] = (slice_index += 1).to_s if zero_ci_index

rspec_extra = ARGV

# Files: from stdin or auto-discover
spec_files = if read_stdin
  $stdin.read.split.reject(&:empty?)
else
  Dir.glob('spec/**/*_spec.rb').sort
end

if spec_files.empty?
  warn 'No spec files found'
  exit 1
end

# Request slice from server
run_id = ENV['CI_RUN_ID'] ||= "local-#{Time.now.to_i}"

uri = URI("#{DISTRIBUTOR_URL}/api/slice?slice=#{slice_index}.#{slice_total}&run_id=#{run_id}")
http = Net::HTTP.new(uri.host, uri.port)
http.use_ssl = uri.scheme == 'https'

request = Net::HTTP::Post.new(uri.request_uri)
request['Content-Type'] = 'application/json'
request['Content-Encoding'] = 'gzip'
request['Authorization'] = "Bearer #{DISTRIBUTOR_TOKEN}"
payload = {
  run_id: run_id,
  slice_index: slice_index,
  slice_total: slice_total,
  files: spec_files,
  runner_url: ENV['CI_RUNNER_URL']
}.compact
request.body = gzip(JSON.generate(payload))

begin
  response = http.request(request)

  unless response.is_a?(Net::HTTPSuccess)
    warn "Server error: #{response.code} - #{response.body}"
    exit 1
  end

  data = JSON.parse(response.body)
  files_to_run = data['files']
  estimated_ms = data['estimated_ms'].to_i

  if files_to_run.empty?
    warn "Slice #{slice_index}/#{slice_total}: empty, nothing to run"
    exit 1
  end

  estimate = if estimated_ms > 0
    total_sec = estimated_ms / 1000
    if total_sec >= 60
      "~#{total_sec / 60}m#{total_sec % 60 > 0 ? "#{total_sec % 60}s" : ""}"
    else
      "~#{total_sec}s"
    end
  end

  slice_url = data['slice_url']

  warn "Slice #{slice_index}/#{slice_total}: #{files_to_run.size}/#{spec_files.size} files#{" #{estimate}" if estimate}#{" #{slice_url}" if slice_url}"
  warn "rspec #{files_to_run.join(' ')}"

  exit 0 if dry_run

  exec(
    'bundle', 'exec', 'rspec',
    '--require', File.expand_path(__FILE__),
    '--format', 'TestDistributorFormatter',
    *(rspec_extra.empty? ? ['--format', 'progress'] : rspec_extra),
    *files_to_run
  )
end
