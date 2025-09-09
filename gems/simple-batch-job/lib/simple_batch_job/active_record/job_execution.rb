require "active_record"
require "dry/monads"
require_relative "../errors"

module SimpleBatchJob
  class JobExecution < ActiveRecord::Base
    include Dry::Monads[:result]

    self.table_name = "simple_batch_job_executions"

    #
    # associations
    #

    belongs_to :batch_job, class_name: "SimpleBatchJob::JobBase", foreign_key: :simple_batch_job_id
    has_many :batch_job_events, class_name: "SimpleBatchJob::JobEvent", foreign_key: :simple_batch_job_execution_id
    has_one :batch_job_error, class_name: "SimpleBatchJob::JobError", foreign_key: :simple_batch_job_execution_id

    alias_method :job, :batch_job
    alias_method :events, :batch_job_events
    alias_method :error, :batch_job_error

    #
    # Scopes
    #

    scope :not_completed, -> {
      joins(:batch_job_events).merge(SimpleBatchJob::JobEvent.not_completed)
    }

    #
    # InstanceMethods
    #

    #
    # @return [Dry::Monads::Result]
    #
    def result
      @_result
    end

    #
    # @return [Symbol]
    #
    def current_event
      batch_job_events.order(created_at: :desc).limit(1).first.name&.to_sym
    end

    #
    # @return [boolish]
    #
    def completed?
      batch_job_events.completed.size > 0
    end

    #
    # @param [String | Symbol] name
    # @param [String] message
    # @param [Proc] block
    # @return [JobEvent]
    #
    def claim_event!(name:, message: nil)
      raise AlreadyCompleted.new if completed?

      batch_job_events.create(batch_job_execution: self, name: name, message: message)
    end

    #
    # @param [String] message
    # @return [void]
    #
    def complete!(message: nil)
      claim_event!(name: :completed, message: message)
    end

    #
    # Record JobbEvent according to the order of the sequence defined in JobBase
    #
    # given block, execute it
    #
    # @param [String] message
    # @yield process chunk for next event
    # @yieldreturn [Dry::Monads::Result<untyped>]
    # @return [Dry::Monads::Result<untyped>]
    # @raise [AlreadyCompleted]
    #
    def proceed!(message: nil, &block)
      result = nil

      seq = batch_job.sequence
      next_sequence = seq[seq.find_index(current_event) + 1]
      raise AlreadyCompleted.new unless next_sequence

      result = block.call if block_given?
      claim_event!(name: next_sequence, message: message)

      result
    end

    #
    # @param [String | Symbol] process
    # @param [String] content
    # @return [JobError]
    #
    def error!(process:, content:)
      create_batch_job_error(process: process, content: content)
    end
  end
end
