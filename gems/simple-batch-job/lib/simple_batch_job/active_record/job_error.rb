module SimpleBatchJob
  class JobError < ActiveRecord::Base
    self.table_name = "simple_batch_job_errors"

    belongs_to :batch_job_execution, class_name: "SimpleBatchJob::JobExecution", foreign_key: :simple_batch_job_execution_id
    alias_method :execution, :batch_job_execution

    validates :process, length: {maximum: STRING_COLUMN_LIMIT}
  end
end
