require "spec_helper"
require "timeout"
require "tmpdir"

class TestingBatchJob < SimpleBatchJob::JobBase
  self.sequence = [:abc, :def]
end

class OtherTestingBatchJob < SimpleBatchJob::JobBase
  self.sequence = [:abc, :def]
end

class TestingOperation < SimpleBatchJob::OperationBase
  attr_reader :execution

  self.job_processor = SimpleBatchJob::MutexFileJobProcessor.new(base_path: File.join(__dir__, "tmp/lock_files"))

  class << self
    def execute(
      *args,
      job_class: TestingBatchJob,
      message: nil,
      reentrant: false,
      **kwargs
    )
      super(*args, job_class: job_class, message: message, reentrant: reentrant, job_processor: TestingOperation.processor, **kwargs)
    end

    def running?(job_class: TestingBatchJob, job_processor: TestingOperation.processor)
      super
    end
  end
end

class TestingOperationWithSuccess < TestingOperation
  def call(**opts)
    proceed! do
      step Success(true)
    end

    proceed! do
      step Success(true)
    end
  end
end

class TestingOperationWithExtraArgsAndSuccess < TestingOperation
  def call(arg1:)
    proceed! do
      step Success(true)
    end

    proceed! do
      step Success(true)
    end

    arg1
  end
end

class TestingOperationWithFailure < TestingOperation
  def call(**opts)
    proceed! do
      step Failure(false)
    end

    proceed! do
      step Success(true)
    end
  end
end

class TestingOperationWithException < TestingOperation
  def call
    proceed! do
      raise StandardError.new
    end
  end
end

class TestingOperationWithFailureBlock < TestingOperation
  #
  # @param [untyped] **opts
  #
  def call(**opts)
    # don't believe this result with reentrant in mind
    result = proceed! do # rubocop:disable Lint/UselessAssignment
      step Success(true)
    end

    proceed! do
      step Failure(false)
    end

    # not allowed below
    # step(@execution.proceed! do
    #   Failure(false)
    # end)
  end
end

class TestingSlowOperation < TestingOperation
  def call(**opts)
    proceed! do
      sleep 2
      step Success(true)
    end
  end
end

describe SimpleBatchJob::OperationBase do
  describe "job processor selection" do
    let(:operation) { Class.new(described_class) }
    let(:job) { TestingBatchJob.create! }
    let(:file_processor) { SimpleBatchJob::MutexFileJobProcessor.new(base_path: @lock_dir) }

    around do |example|
      Dir.mktmpdir do |dir|
        @lock_dir = Pathname.new(dir)
        example.run
      end
    end

    context "when the call overrides the operation's setting" do
      it "uses the per-call lock for execution and status checks" do
        operation.job_processor = SimpleBatchJob::MutexFileJobProcessor.new(base_path: @lock_dir / "configured")

        file_processor.call(job: job) do
          assert { operation.running?(job_class: TestingBatchJob) == false }
          assert { operation.running?(job_class: TestingBatchJob, job_processor: file_processor) == true }
          result = operation.execute(job_class: TestingBatchJob, job_processor: file_processor)
          assert { result.failure? }
          assert { job.executions.empty? }
        end
      end
    end

    context "when only the operation is configured" do
      it "uses the configured file lock for execution and status checks" do
        operation.job_processor = file_processor

        file_processor.call(job: job) do
          assert { operation.running?(job_class: TestingBatchJob) == true }
          result = operation.execute(job_class: TestingBatchJob)
          assert { result.failure? }
          assert { job.executions.empty? }
        end
      end
    end

    context "on SQLite without an explicit processor", if: ActiveRecord::Base.connection_db_config.adapter == "sqlite3" do
      it "uses the default file lock for execution and status checks" do
        stub_const("Rails", double(root: @lock_dir))
        file_lock = SimpleBatchJob::MutexFileJobProcessor.new(base_path: @lock_dir / "storage/lock_files")

        file_lock.call(job: job) do
          assert { operation.running?(job_class: TestingBatchJob) == true }
          result = operation.execute(job_class: TestingBatchJob)
          assert { result.failure? }
          assert { job.executions.empty? }
        end
      end
    end
  end
end

describe "2 step Operation" do
  include Dry::Monads[:result]

  describe TestingOperationWithSuccess do
    before {
      result = TestingOperationWithSuccess.execute
      @execution = result.value!
    }

    it {
      assert {
        @execution.result == Success(true)
      }
    }

    it {
      assert {
        @execution.completed?
      }
    }

    it {
      assert {
        @execution.error.nil?
      }
    }
  end

  describe "TestingOperationWithSuccess with extra args" do
    it {
      result = TestingOperationWithExtraArgsAndSuccess.execute(arg1: "foo")
      execution = result.value!

      assert {
        execution.result == Success("foo")
      }
    }
  end

  describe TestingOperationWithFailure do
    before {
      result = TestingOperationWithFailure.execute
      @execution = result.failure
    }

    it {
      assert {
        @execution.result == Failure(false)
      }
    }

    it {
      assert {
        @execution.current_event == :invoked
      }
    }

    it {
      assert {
        !@execution.completed?
      }
    }
  end

  describe TestingOperationWithException do
    before {
      @error = nil
      ActiveSupport::Notifications.subscribe "simple_batch_job.exception" do |ex|
        @error = ex.payload
      end

      result = TestingOperationWithException.execute
      @execution = result.failure
    }

    it {
      assert {
        @execution.error.is_a? SimpleBatchJob::JobError
      }
    }

    it {
      assert {
        @execution.error.process == "abc"
      }
    }

    it {
      assert {
        @error.is_a? StandardError
      }
    }

    it {
      assert {
        @error.backtrace.size > 0
      }
    }
  end

  describe TestingOperationWithFailureBlock do
    def history(execution)
      execution.batch_job_events.order(:created_at).pluck(:name, :message)
    end

    describe "basic operation" do
      before {
        result = TestingOperationWithFailureBlock.execute
        @execution = result.failure
      }

      it {
        assert {
          @execution.result == Failure(false)
        }
      }

      it {
        assert {
          !@execution.completed?
        }
      }

      it {
        assert {
          @execution.current_event == :abc
        }
      }
    end

    describe "reentrant operation /w reentrant: false" do
      before {
        result1 = TestingOperationWithFailureBlock.execute
        @execution1 = result1.failure
        result2 = TestingOperationWithFailureBlock.execute
        @execution2 = result2.failure
      }

      it {
        assert {
          JSON.dump(history(@execution1)) == JSON.dump(history(@execution2))
        }
      }
    end

    describe "reentrant operation /w reentrant: true" do
      before {
        result1 = TestingOperationWithFailureBlock.execute(reentrant: true)
        @execution1 = result1.failure
        result2 = TestingOperationWithFailureBlock.execute(reentrant: true)
        @execution2 = result2.failure
      }

      it {
        assert {
          history(@execution1).size == history(@execution2).size
        }
      }

      it {
        assert {
          history(@execution1).map { |_, message| message } != history(@execution2).map { |_, message| message }
        }
      }
    end

    describe "reentrant operation /w reentrant: true after another job completed" do
      before {
        TestingOperationWithFailureBlock.execute(reentrant: true)
        TestingOperationWithSuccess.execute(job_class: OtherTestingBatchJob)
        @execution = TestingOperationWithFailureBlock.execute(reentrant: true).failure
      }

      it {
        assert {
          history(@execution)[1] == ["abc", "skip until catch up with last wip execution"]
        }
      }
    end
  end
end

describe "TestingSlowOperation and double execution" do
  describe "already running ( parallel )" do
    before {
      started = Queue.new
      allow_any_instance_of(SimpleBatchJob::JobExecution).to receive(:proceed!).and_wrap_original do |original, **kwargs, &block|
        original.call(**kwargs) do
          started << true
          block.call
        end
      end
      @t = Thread.new { TestingSlowOperation.execute }
      Timeout.timeout(5) { started.pop }
    }
    after {
      # wait for the killed thread to release the lock in its ensure
      @t.kill.join
    }

    it {
      assert {
        TestingSlowOperation.running?
      }
    }

    it {
      result2 = TestingSlowOperation.execute

      assert {
        result2.failure?
      }
    }
  end

  describe "invoke in order sequentially, secceed in turn" do
    it {
      result1 = TestingSlowOperation.execute
      result2 = TestingSlowOperation.execute

      assert {
        result1.success? && result2.success?
      }
    }
  end
end
