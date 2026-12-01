require "dry/monads"
require_relative "job_processor"

module SimpleBatchJob
  #
  # JobProcessor using file locks.
  #
  # Exclusion reaches processes sharing the same base_path (in practice, the same host).
  # A guard file named job.guardfile is created under base_path while the job is running.
  #
  # @see JobProcessor
  #
  class MutexFileJobProcessor
    include JobProcessor
    include Dry::Monads[:result]

    #
    # @param [String | nil] base_path - directory path to store mutex and guard files
    #
    def initialize(base_path: nil)
      @base_path = base_path
    end

    #
    # @return [Pathname]
    # @raise [BasePathNotSpecified]
    #
    def base_path
      if @base_path
        Pathname.new(@base_path)
      elsif defined?(Rails) && Rails.respond_to?(:root)
        Rails.root.join("storage", "lock_files")
      else
        raise BasePathNotSpecified.new "base_path must be specified in non-Rails environments"
      end
    end

    #
    # @return [Pathname]
    #
    def mutex
      base_path.join("mutex")
    end

    #
    # @param [JobBase] job - instance of job subclass
    # @return [Pathname]
    #
    def guardfile(job:)
      base_path.join(job.guardfile)
    end

    #
    # @yield code block want to control excusively
    # @yieldreturn [untyped]
    #
    def with_mutex(&block)
      prepare_mutex!
      File.open(mutex, "w") do |f|
        f.flock(File::LOCK_EX)
        block.call
      end
    end

    #
    # @param [JobBase] job - instance of JobBase subclass
    # @yield [job] all code with operation and ActiveRecord recording and more
    # @yieldparam [JobBase] job - instance of Job subclass
    # @yieldreturn [Dry::Monads::Result<untyped>]
    #
    def call(job:, &block)
      @job = job
      result = nil

      with_mutex do
        g = guardfile(job: job)
        if running?(job: job)
          return Failure("#{job.class} busy, skipped.")
        else
          File.write(g, "")
        end
      end

      begin
        result = block.call(job: job)
      ensure
        with_mutex do
          FileUtils.rm(guardfile(job: job))
        end
      end

      result
    end

    #
    # @return [Integer | nil]
    #
    def prepare_mutex!
      prepare_base_path!
      File.write(mutex, "") unless File.exist? mutex
    end

    #
    # @return [Array<String>]
    #
    def prepare_base_path!
      FileUtils.mkdir_p(base_path) unless File.exist? mutex
    end

    #
    # @return [boolish]
    #
    def running?(job:)
      File.exist?(guardfile(job: job))
    end
  end
end
