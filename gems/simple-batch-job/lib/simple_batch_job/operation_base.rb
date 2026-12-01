require "dry/operation"
require "dry/monads"

module SimpleBatchJob
  class OperationBase < Dry::Operation
    include Dry::Monads[:result]
    extend Dry::Monads[:result]

    class << self
      #
      # @param [JobProcessor] job_processor - JobProcessor instance
      #
      def job_processor=(job_processor)
        @_job_processor = job_processor
      end

      #
      # @return [JobProcessor] job_processor - JobProcessor instance
      #
      def processor
        @_job_processor
      end

      #
      # @param [JobBase] job_class - subclass of JobBase
      # @param [String] message
      # @param [boolish] reentrant
      # @param [Organizer] organizer - organizer class
      # @param [JobProcessor] job_processor - JobProcessor instance
      # @return [Dry::Monads::Result<JobExecution | String>]
      #
      def execute(
        *args,
        job_class:,
        message: nil,
        reentrant: false,
        organizer: Organizer,
        job_processor: nil,
        **kwargs
      )
        job_processor ||= processor || default_job_processor(job_class)
        org = organizer.new(job_class: job_class, job_processor: job_processor, reentrant: reentrant)
        org.call(*args, operation: self, message: message, **kwargs)
      end

      #
      # @param [JobBase] job - subclass of JobBase
      # @param [JobProcessor] job_processor
      # @return [boolish]
      #
      def running?(job_class:, job_processor: nil)
        job_processor ||= processor || default_job_processor(job_class)
        job_processor.running?(job: job_class.create_or_find_by(type: job_class.to_s))
      end

      private

      def default_job_processor(job_class)
        # Choose from the job model's pool, not the application's primary pool.
        case job_class.connection_pool.with_connection(&:adapter_name)
        when "PostgreSQL", "Mysql2", "Trilogy"
          RowLockJobProcessor.new
        else
          MutexFileJobProcessor.new
        end
      end
    end

    #
    # @param [Method | Proc] proceeder
    #
    def initialize(proceeder: nil)
      @proceeder = proceeder
    end

    #
    # given block, execute it
    # ( with event recording when called from organizer )
    #
    # @param [String] message - message for recording event
    # @yield process chunk for next event
    # @yieldreturn [Dry::Monads::Result<untyped>]
    # @return [Dry::Monads::Result<untyped>]
    #
    def proceed!(message: nil, &block)
      if @proceeder
        @proceeder.call(message: message) do
          block.call
        end
      else
        block.call
      end
    end
  end
end
