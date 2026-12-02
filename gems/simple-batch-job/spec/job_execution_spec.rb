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

  describe "#current_event without any events" do
    let(:execution) { EventOrderTestingJob.create!.executions.create! }

    it {
      assert { execution.current_event.nil? }
    }
  end

  describe "#error! with a process name longer than 255 characters" do
    let(:execution) { EventOrderTestingJob.create!.executions.create! }

    it {
      assert { execution.error!(process: "a" * 255, content: "failed").persisted? }
    }

    it {
      assert { !execution.error!(process: "a" * 256, content: "failed").persisted? }
    }
  end

  describe "#claim_event! with a name longer than 255 characters" do
    let(:execution) { EventOrderTestingJob.create!.executions.create! }

    it {
      assert { !execution.claim_event!(name: "a" * 256).persisted? }
    }
  end
end
