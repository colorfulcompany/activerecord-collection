class CreateSimpleBatchJobLocks < ActiveRecord::Migration[6.0]
  def change
    options = %w[Mysql2 Trilogy].include?(connection.adapter_name) ? {options: "ENGINE=InnoDB"} : {}
    create_table :simple_batch_job_locks, **options do |t|
      t.string :lock_key, limit: 64, null: false, index: {unique: true}
    end
  end
end
