class FixSimpleBatchJobColumnTypes < ActiveRecord::Migration[6.0]
  CREATED_AT_TABLES = %i[
    simple_batch_job_executions
    simple_batch_job_events
    simple_batch_job_errors
  ].freeze

  def up
    change_column :simple_batch_job_errors, :content, :text, limit: 16_777_215, null: false
    change_column :simple_batch_job_events, :message, :text, limit: 16_777_215
    CREATED_AT_TABLES.each do |table|
      change_column table, :created_at, :datetime, precision: 6, null: false
    end
  end

  def down
    change_column :simple_batch_job_errors, :content, :string, null: false
    change_column :simple_batch_job_events, :message, :string
    CREATED_AT_TABLES.each do |table|
      change_column table, :created_at, :datetime, null: false
    end
  end
end
