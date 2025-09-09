# frozen_string_literal: true

require "rake/tasklib"
require "fileutils"

module SimpleBatchJob
  #
  # Usage: write as below in your Rakefile
  # ```
  # require "simple_batch_job/tasks"
  # SimpleBatchJob::Tasks.new
  # ```
  #
  class Tasks < Rake::TaskLib
    attr_accessor :verbose

    # options: { verbose: true/false }
    def initialize(options = {})
      env_verbose = ENV["VERBOSE"] == "1" || ENV["VERBOSE"] == "true"
      @verbose = options.fetch(:verbose, env_verbose)
      define
    end

    def define
      namespace :simple_batch_job do
        tasks = self
        desc "Copy migration file to your project with current timestamp"
        task :install do
          source_dir = File.expand_path("../../db/migrate", __dir__)
          target_dir = File.join(Dir.pwd, "db", "migrate")

          files = Dir.glob(File.join(source_dir, "*.rb")).sort

          dests = tasks.dest_files(files, target_dir)
          abort("[ERROR] destination exists: \n" + dests.join("\n")) if dests.any? { |e| File.exist?(e) }

          # Phase 2: perform copies
          FileUtils.mkdir_p(target_dir)
          files.zip(dests).each do |src, dest|
            abort("[ERROR] destination exists: \n" + dests.join("\n")) if File.exist?(dest)

            FileUtils.cp(src, dest, verbose: @verbose)
          end

          puts "[simple_batch_job] install finished" if @verbose
        end
      end
    end

    #
    # @param [Array<String>] files
    # @param [String] target_dir
    # @return [Array<String>]
    #
    def dest_files(files, target_dir)
      start_time = Time.now.strftime("%Y%m%d%H%M%S").to_i

      files.map.with_index do |src, i|
        name = File.basename(src).sub(/^\d+_/, "")
        File.join(target_dir, "#{start_time + i}_#{name}")
      end
    end
  end
end
