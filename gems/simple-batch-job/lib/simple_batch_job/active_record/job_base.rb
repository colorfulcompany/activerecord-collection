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
    # Callbacks
    #

    after_initialize do
      raise SequenceNotDefined.new if sequence.nil?
    end

    #
    # Scopes
    #

    scope :not_completed, ->(id = nil) {
      rel = joins(batch_job_executions: :batch_job_events).merge(SimpleBatchJob::JobEvent.not_completed)
      rel = rel.where(id: id) if id
      rel
    }

    #
    # ClassMethods
    #

    class << self
      #
      # @param [Array<Symbol>]
      # @param [Array<Symbol>]
      #
      def sequence=(seq)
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
      SimpleBatchJob::JobExecution.not_completed.first&.current_event
    end

    #
    # @return [boolish]
    #
    def incompleted?
      self.class.not_completed(id).size > 0
    end
  end
end
