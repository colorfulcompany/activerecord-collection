module SimpleBatchJob
  class JobEvent < ActiveRecord::Base
    self.table_name = "simple_batch_job_events"

    #
    # associations
    #

    belongs_to :batch_job_execution, class_name: "SimpleBatchJob::JobExecution", foreign_key: :simple_batch_job_execution_id
    alias_method :execution, :batch_job_execution

    validates :name, length: {maximum: STRING_COLUMN_LIMIT}
  end
end
