require "spec_helper"

class EventOrderTestingJob < SimpleBatchJob::JobBase
  self.sequence = [:first, :second]
end

describe SimpleBatchJob::JobExecution do
  describe "#current_event when events share the same created_at" do
    let(:execution) {
      timestamp = Time.utc(2025, 1, 1, 12, 0, 0)
      execution = EventOrderTestingJob.create!.executions.create!(created_at: timestamp)
      execution.events.create!(name: :first, created_at: timestamp)
      execution.events.create!(name: :second, created_at: timestamp)
      execution
    }

    it {
      assert { execution.current_event == :second }
    }
  end
end
