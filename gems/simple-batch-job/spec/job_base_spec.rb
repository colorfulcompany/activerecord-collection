require "spec_helper"

class CompletionTestingJob < SimpleBatchJob::JobBase
  self.sequence = [:work]
end

class OtherCompletionTestingJob < SimpleBatchJob::JobBase
  self.sequence = [:work]
end

describe SimpleBatchJob::JobBase do
  def run(job, events)
    execution = job.executions.create!
    events.each { |name| execution.claim_event!(name: name) }
    execution
  end

  let(:job) { CompletionTestingJob.create! }
  let(:other_job) { OtherCompletionTestingJob.create! }

  describe "when the latest execution of the job stopped halfway" do
    before {
      run(job, %i[invoked work])
      run(other_job, %i[invoked work completed])
    }

    it {
      assert { job.incompleted? }
    }

    it {
      assert { job.last_got_event == :work }
    }

    it {
      assert { !other_job.incompleted? }
    }

    it {
      assert { other_job.last_got_event.nil? }
    }
  end

  describe "when a stopped execution was followed by a completed one" do
    before {
      run(job, %i[invoked work])
      run(job, %i[invoked work completed])
      run(other_job, %i[invoked])
    }

    it {
      assert { !job.incompleted? }
    }

    it {
      assert { job.last_got_event.nil? }
    }
  end

  describe "when the job has never been executed" do
    it {
      assert { !job.incompleted? }
    }

    it {
      assert { job.last_got_event.nil? }
    }
  end
end
