class CreateBatchJobs < ActiveRecord::Migration[6.0]
  def change
    create_table :simple_batch_jobs do |t|
      t.string :type, null: false, index: { unique: true }
      t.string :description
      t.timestamps
    end

    create_table :simple_batch_job_executions do |t|
      t.references :simple_batch_job, foreign_key: true
      t.datetime :created_at, null: false
    end

    create_table :simple_batch_job_events do |t|
      t.references :simple_batch_job_execution, foreign_key: true
      t.string :name, null: false
      t.string :message
      t.datetime :created_at, null: false
    end

    create_table :simple_batch_job_errors do |t|
      t.references :simple_batch_job_execution, foreign_key: true
      t.string :process, null: false
      t.string :content, null: false
      t.datetime :created_at, null: false
    end
  end
end
