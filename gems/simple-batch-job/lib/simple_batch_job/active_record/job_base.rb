require "active_record"
require "dry/monads"
require_relative "../errors"

module SimpleBatchJob
  class JobBase < ActiveRecord::Base
    include Dry::Monads[:result]

    self.table_name = "simple_batch_jobs"

    #
    # associations
    #

    has_many :batch_job_executions, class_name: "SimpleBatchJob::JobExecution", foreign_key: :simple_batch_job_id
    alias_method :executions, :batch_job_executions

    #
    # validations
    #

    validates :description, length: {maximum: STRING_COLUMN_LIMIT}

    #
    # Callbacks
    #

    after_initialize do
      raise SequenceNotDefined.new if sequence.nil?
    end

    #
    # ClassMethods
    #

    class << self
      #
      # @param [Array<Symbol>]
      # @param [Array<Symbol>]
      # @raise [SequenceNameTooLong] when a name exceeds STRING_COLUMN_LIMIT
      #
      def sequence=(seq)
        too_long = seq.select { |name| name.to_s.length > STRING_COLUMN_LIMIT }
        raise SequenceNameTooLong, "sequence names must be #{STRING_COLUMN_LIMIT} characters or less: #{too_long.inspect}" if too_long.any?

        @_sequence = [:invoked] + seq + [:completed]
      end

      #
      # @param [String] guardfile
      #
      def guardfile=(guardfile)
        @_guardfile = guardfile
      end
    end

    #
    # InstanceMethods
    #

    #
    # @return [Array<Symbol>]
    #
    def sequence
      self.class.instance_variable_get :@_sequence
    end

    #
    # @return [String]
    #
    def guardfile
      self.class.instance_variable_get(:@_guardfile) || self.class.to_s.underscore
    end

    #
    # @return [Symbol, nil]
    #
    def last_got_event
      execution = latest_execution
      execution.current_event if execution && !execution.completed?
    end

    #
    # @return [boolish]
    #
    def incompleted?
      execution = latest_execution
      !execution.nil? && !execution.completed?
    end

    private

    #
    # @return [JobExecution, nil]
    #
    def latest_execution
      batch_job_executions.order(created_at: :desc, id: :desc).first
    end
  end
end
