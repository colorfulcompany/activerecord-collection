require "dry/monads"
require_relative "errors"

module SimpleBatchJob
  class Organizer
    include Dry::Monads[:result]

    #
    # @param [JobBase] job_class - batch job subclass
    # @param [JobProcessor] job_processor - JobProcessor instance
    # @param [boolish] reentrant
    # @param [boolish] raise_error
    #
    def initialize(job_class:, job_processor:, reentrant: false, raise_error: false)
      @job = job_class.create_or_find_by(type: job_class.to_s)
      @job_processor = job_processor
      @reentrant = reentrant
      @sequence = @job.sequence
      @last_got_event = @job.last_got_event
      @raise_error = raise_error || (defined?(Rails) && Rails.respond_to?(:env) && Rails.env.production?)
    end
    attr_reader :sequence, :execution, :reentrant, :last_got_event, :raise_error

    #
    # roles:
    #   * wrap job operation with processor, and record first and last event
    #   * rescue all exceptions and publish as events and store to ActiveRecord
    #
    # expected of job_processor (see JobProcessor):
    #   * lock per job class (identified by job.guardfile) around the whole execution,
    #     including recording JobExecution and events
    #   * when the job lock is busy, do not wait for its release; return Failure(String)
    #     without yielding, so no JobExecution is created (setup may still wait)
    #   * release the lock even when the block raises
    #
    # @param [OperationBase] operation - subclass of Operation
    # @param [String] message - start message
    # @return [Dry::Monads::Result<JobExecution>] or Failure(String) when the job is busy
    #
    def call(*args, operation:, message: nil, **kwargs)
      @job_processor.call(job: @job) do
        ex = @job.batch_job_executions.create(batch_job: @job)
        @execution = ex

        ex.claim_event!(name: :invoked, message: message)
        result = nil
        begin
          result = operation.new(proceeder: method(:proceed!)).call(*args, **kwargs)
        rescue => e
          ActiveSupport::Notifications.instrument("simple_batch_job.exception", e) do
            result = Failure(e.full_message(highlight: false))
          end
          raise e if raise_error
        end

        ex.instance_variable_set :@_result, result
        if result.success?
          ex.complete!
        else
          ex.error!(
            process: sequence[sequence.find_index(ex.current_event) + 1],
            content: result.failure
          )
        end
        ex.freeze

        result.either(->(r) { Success(ex) }, ->(r) { Failure(ex) })
      end
    end

    #
    # responsible for event recoding with JobExecution and branching
    # execution and skipping process when reentrant
    #
    # @param [String] message - message for recording event
    # @yield process chunk for next event
    # @yieldreturn [Dry::Monads::Result<untyped>]
    # @return [Dry::Monads::Result<untyped>]
    # @raise [ProceedWithoutOperationChunkBlock]
    #
    def proceed!(message: nil, &block)
      raise ProceedWithoutOperationChunkBlock.new unless block_given?

      idx = sequence.find_index(execution.current_event)

      if last_got_event && reentrant && idx < sequence.find_index(last_got_event)
        execution.proceed!(message: "skip until catch up with last wip execution") do
          Success(:skip)
        end
      else
        execution.proceed!(message: message) do
          block.call
        end
      end
    end
  end
end
