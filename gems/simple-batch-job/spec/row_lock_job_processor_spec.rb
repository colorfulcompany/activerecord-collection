require "spec_helper"
require "json"
require "rbconfig"
require "securerandom"
require "timeout"

class RowLockTestingJob < SimpleBatchJob::JobBase
  self.sequence = [:work]
end

class RowLockSameGuardJob < SimpleBatchJob::JobBase
  self.sequence = [:work]
  self.guardfile = "row_lock_testing_job"
end

class RowLockOtherJob < SimpleBatchJob::JobBase
  self.sequence = [:work]
end

class RowLockTestingOperation < SimpleBatchJob::OperationBase
  def call(ready:, release:)
    RowLockTestingJob.first.update!(description: "visible")
    proceed! do
      ready << true
      release.pop
      Success(true)
    end
  end
end

module RowLockSpecSupport
  module_function

  def define_record(name, config)
    record = Object.const_set(name, Class.new(ActiveRecord::Base) { self.abstract_class = true })
    record.establish_connection(config)
    record
  end

  def remove_record(name)
    return unless Object.const_defined?(name, false)

    Object.const_get(name, false).remove_connection
    Object.send(:remove_const, name)
  end

  def while_locked(processor, job)
    ready = Queue.new
    release = Queue.new
    thread = Thread.new do
      processor.call(job: job) do
        ready << true
        release.pop
        Dry::Monads::Success(true)
      end
    end
    Timeout.timeout(5) { ready.pop }
    yield
  ensure
    release << true
    thread&.value
  end

  def spawn_lock_worker(config, job, namespace, output)
    script = <<~RUBY
      require "active_record"
      require "json"
      require "simple_batch_job"
      class RowLockChildRecord < ActiveRecord::Base
        self.abstract_class = true
      end
      RowLockChildRecord.establish_connection(JSON.parse(ENV.fetch("ROW_LOCK_CONFIG"), symbolize_names: true))
      job = Struct.new(:guardfile).new(ENV.fetch("ROW_LOCK_GUARD"))
      processor = SimpleBatchJob::RowLockJobProcessor.new(
        connection_class: RowLockChildRecord, namespace: ENV.fetch("ROW_LOCK_NAMESPACE")
      )
      processor.call(job: job) do
        puts "locked"
        $stdout.flush
        sleep
      end
    RUBY
    Process.spawn(
      {
        "ROW_LOCK_CONFIG" => JSON.generate(config.merge(pool: 2)),
        "ROW_LOCK_GUARD" => job.guardfile, "ROW_LOCK_NAMESPACE" => namespace
      },
      RbConfig.ruby, "-I#{File.expand_path("../lib", __dir__)}", "-e", script, out: output
    )
  end
end

describe SimpleBatchJob::RowLockJobProcessor, :without_db_transaction do
  adapter = ActiveRecord::Base.connection_db_config.adapter

  let(:job) { RowLockTestingJob.new }

  context "on SQLite", if: adapter == "sqlite3" do
    it "rejects row locks" do
      processor = described_class.new

      expect { processor.call(job: job) { raise "must not run" } }.to raise_error(SimpleBatchJob::UnsupportedAdapter)
      expect { processor.running?(job: job) }.to raise_error(SimpleBatchJob::UnsupportedAdapter)
    end
  end

  context "on a database that supports row locks", if: %w[postgresql trilogy mysql2].include?(adapter) do
    before(:context) do
      @db_config = ActiveRecord::Base.connection_db_config.configuration_hash.merge(pool: 8)
      RowLockSpecSupport.define_record(:RowLockSpecRecord, @db_config)
    end

    after(:context) { RowLockSpecSupport.remove_record(:RowLockSpecRecord) }

    let(:lock_pool) { RowLockSpecRecord.connection_pool }
    let(:processor) { described_class.new(connection_class: RowLockSpecRecord, namespace: SecureRandom.hex(8)) }

    describe "job execution" do
      it "returns the job result and releases the lock" do
        result = processor.call(job: job) { |job:| Dry::Monads::Success(job) }

        assert { result == Dry::Monads::Success(job) }
        assert { processor.running?(job: job) == false }
      end

      context "when another session holds the lock" do
        it "skips the job without waiting or yielding" do
          other = described_class.new(namespace: processor.namespace)

          RowLockSpecSupport.while_locked(processor, job) do
            assert { other.running?(job: job) == true }
            result = Timeout.timeout(2) { other.call(job: job) { raise "must not run" } }
            assert { result.failure? }
          end

          assert { other.running?(job: job) == false }
        end
      end

      it "skips a nested call for the same lock" do
        processor.call(job: job) do
          result = processor.call(job: job) { raise "must not run" }
          assert { result.failure? }
        end
      end

      it "runs the job only once when two workers first use the same key" do
        start = Queue.new
        ready = Queue.new
        release = Queue.new
        results = Queue.new
        workers = Array.new(2) do
          Thread.new do
            start.pop
            result = processor.call(job: job) do
              ready << true
              release.pop
              Dry::Monads::Success(true)
            end
            results << result
          end
        end

        2.times { start << true }
        Timeout.timeout(5) { ready.pop }
        busy = Timeout.timeout(5) { results.pop }
        assert { busy.failure? }
        release << true
        result = Timeout.timeout(5) { results.pop }
        assert { result.success? }
      ensure
        2.times { release << true }
        workers.each(&:value)
      end

      context "when the job raises" do
        it "releases the lock and connection even on ActiveRecord::Rollback" do
          busy_before = lock_pool.stat[:busy]
          expect { processor.call(job: job) { raise "boom" } }.to raise_error(RuntimeError, "boom")
          expect { processor.call(job: job) { raise ActiveRecord::Rollback, "job rollback" } }
            .to raise_error(ActiveRecord::Rollback, "job rollback")

          assert { lock_pool.stat[:busy] == busy_before }
          assert { processor.running?(job: job) == false }
        end

        it "propagates the job's lock timeout instead of reporting busy" do
          expect { processor.call(job: job) { raise ActiveRecord::LockWaitTimeout, "job error" } }
            .to raise_error(ActiveRecord::LockWaitTimeout, "job error")
          assert { processor.running?(job: job) == false }
        end
      end

      context "while a job runs with the default processor" do
        it "exposes its execution record and shares the lock with explicit row locking" do
          ready = Queue.new
          release = Queue.new
          worker = Thread.new do
            RowLockTestingOperation.execute(job_class: RowLockTestingJob, ready: ready, release: release)
          ensure
            ActiveRecord::Base.connection_pool.release_connection
          end

          Timeout.timeout(5) { ready.pop }
          running_job = RowLockTestingJob.first!
          assert { running_job.description == "visible" }
          assert { running_job.executions.count == 1 }
          assert { running_job.executions.first.events.pluck(:name) == ["invoked"] }

          assert { RowLockTestingOperation.running?(job_class: RowLockTestingJob) == true }
          explicit = described_class.new
          assert { RowLockTestingOperation.running?(job_class: RowLockTestingJob, job_processor: explicit) == true }
          result = Timeout.timeout(2) do
            RowLockTestingOperation.execute(job_class: RowLockTestingJob, ready: ready, release: release)
          end
          assert { result.failure? }

          release << true
          completed = worker.value
          assert { completed.success? }
        ensure
          release << true
          worker&.value
        end
      end
    end

    describe "lock scope" do
      it "shares equal guardfiles but separates other keys and namespaces" do
        other_namespace = described_class.new(connection_class: RowLockSpecRecord, namespace: "other")

        RowLockSpecSupport.while_locked(processor, job) do
          assert { processor.running?(job: RowLockSameGuardJob.new) == true }
          assert { processor.running?(job: RowLockOtherJob.new) == false }
          assert { other_namespace.running?(job: job) == false }
        end
      end
    end

    describe "#running?" do
      context "before a lock row exists" do
        it "returns false without inserting or waiting for the row" do
          assert { processor.running?(job: job) == false }

          lock_pool.with_connection do |connection|
            key = connection.quote(processor.lock_key(job: job))
            rows = connection.exec_query("SELECT 1 FROM simple_batch_job_locks WHERE lock_key = #{key}")
            assert { rows.empty? }

            connection.transaction do
              connection.execute("INSERT INTO simple_batch_job_locks (lock_key) VALUES (#{key})")
              running = Timeout.timeout(2) { processor.running?(job: job) }
              assert { running == false }
              raise ActiveRecord::Rollback
            end
          end
        end
      end
    end

    describe "lock connections" do
      context "when the pool pins a connection" do
        before { skip "connection pinning is not available" unless lock_pool.respond_to?(:pin_connection!) }

        it "rejects a connection with an open transaction" do
          lock_pool.pin_connection!(false)
          expect { processor.call(job: job) { raise "must not run" } }.to raise_error(SimpleBatchJob::UnsafeLockConnection)
        ensure
          lock_pool.unpin_connection!
        end

        it "rejects the connection even after its transaction ends" do
          lock_pool.pin_connection!(false)
          lock_pool.checkout.commit_transaction
          expect { processor.call(job: job) { raise "must not run" } }.to raise_error(SimpleBatchJob::UnsafeLockConnection)
        ensure
          lock_pool.unpin_connection!
        end

        it "rejects the connection even if the caller has another lease" do
          skip "connection leases are not available" unless lock_pool.respond_to?(:lease_connection)

          ready = Queue.new
          release = Queue.new
          lock_pool.lease_connection
          worker = Thread.new do
            lock_pool.pin_connection!(false)
            begin
              lock_pool.checkout.commit_transaction
              ready << true
              release.pop
            ensure
              lock_pool.unpin_connection!
            end
          end

          Timeout.timeout(5) { ready.pop }
          expect { processor.call(job: job) { raise "must not run" } }.to raise_error(SimpleBatchJob::UnsafeLockConnection)
        ensure
          if release
            release << true
            worker&.value
            lock_pool.release_connection
          end
        end
      end

      context "when the pool cannot provide a spare connection" do
        it "returns the connection it already checked out" do
          record = RowLockSpecSupport.define_record(:RowLockSmallPoolRecord, @db_config.merge(pool: 1, checkout_timeout: 0.1))
          processor = described_class.new(connection_class: record)

          expect { processor.call(job: job) { raise "must not run" } }.to raise_error(ActiveRecord::ConnectionTimeoutError)
          assert { record.connection_pool.stat[:busy] == 0 }
        ensure
          RowLockSpecSupport.remove_record(:RowLockSmallPoolRecord)
        end
      end

      context "when a separate worker process is killed" do
        it "releases the lock" do
          reader, writer = IO.pipe
          pid = RowLockSpecSupport.spawn_lock_worker(@db_config, job, processor.namespace, writer)
          writer.close
          status = Timeout.timeout(10) { reader.gets }
          assert { status == "locked\n" }
          assert { processor.running?(job: job) == true }

          Process.kill("KILL", pid)
          Process.wait(pid)
          pid = nil

          Timeout.timeout(10) { sleep 0.01 while processor.running?(job: job) }
          assert { processor.running?(job: job) == false }
        ensure
          writer&.close unless writer&.closed?
          reader&.close
          if pid
            begin
              Process.kill("KILL", pid)
            rescue Errno::ESRCH
            end
            Process.wait(pid)
          end
        end
      end

      context "when the lock connection is lost during a job" do
        it "raises instead of reporting success" do
          key = processor.lock_key(job: job)

          expect {
            processor.call(job: job) do
              lock_pool.with_connection { |connection| terminate_lock_connection(connection, key) }
              Timeout.timeout(5) { sleep 0.01 while processor.running?(job: job) }
              Dry::Monads::Success(true)
            end
          }.to raise_error(ActiveRecord::ActiveRecordError)

          result = processor.call(job: job) { Dry::Monads::Success(true) }
          assert { result.success? }
        end
      end
    end

    if adapter == "postgresql"
      def terminate_lock_connection(connection, key)
        pattern = connection.quote("%#{key}%")
        pid = connection.select_value(<<~SQL)
          SELECT pid FROM pg_stat_activity
          WHERE datname = current_database() AND state = 'idle in transaction' AND query LIKE #{pattern}
            AND query LIKE '%FOR UPDATE SKIP LOCKED%'
        SQL
        raise "lock connection not found" unless pid

        connection.select_value("SELECT pg_terminate_backend(#{Integer(pid)})")
      end
    else
      def terminate_lock_connection(connection, _key)
        ids = connection.select_values(<<~SQL)
          SELECT trx.trx_mysql_thread_id FROM information_schema.innodb_trx trx
          JOIN information_schema.processlist p ON p.id = trx.trx_mysql_thread_id
          WHERE p.db = DATABASE() AND p.id <> CONNECTION_ID()
        SQL
        raise "expected exactly one lock connection in the test database" unless ids.size == 1

        connection.execute("KILL #{Integer(ids.first)}")
      end
    end

    context "when PostgreSQL blocks a database object other than the job row", if: adapter == "postgresql" do
      it "raises on a table lock instead of reporting busy" do
        processor.call(job: job) { Dry::Monads::Success(true) }

        lock_pool.with_connection do |connection|
          connection.transaction do
            connection.execute("LOCK TABLE simple_batch_job_locks IN EXCLUSIVE MODE")
            expect { processor.call(job: job) { raise "must not run" } }.to raise_error(ActiveRecord::LockWaitTimeout)
          end
        end
      end

      it "raises on a blocked sequence when trying to create the lock row" do
        record = RowLockSpecSupport.define_record(:RowLockTimeoutRecord, @db_config.merge(variables: {lock_timeout: "50ms"}))
        processor = described_class.new(connection_class: record, namespace: SecureRandom.hex(8))

        lock_pool.with_connection do |connection|
          connection.transaction do
            connection.execute("ALTER SEQUENCE simple_batch_job_locks_id_seq RESTART")
            expect { processor.call(job: job) { raise "must not run" } }.to raise_error(ActiveRecord::LockWaitTimeout)
            raise ActiveRecord::Rollback
          end
        end
      ensure
        RowLockSpecSupport.remove_record(:RowLockTimeoutRecord)
      end

      it "raises on a blocked index when probing for the lock" do
        record = RowLockSpecSupport.define_record(
          :RowLockTimeoutRecord, @db_config.merge(variables: {lock_timeout: "50ms", enable_seqscan: "off"})
        )
        processor = described_class.new(connection_class: record, namespace: SecureRandom.hex(8))
        processor.call(job: job) { Dry::Monads::Success(true) }

        lock_pool.with_connection do |connection|
          connection.transaction do
            connection.execute("REINDEX INDEX index_simple_batch_job_locks_on_lock_key")
            expect { processor.running?(job: job) }.to raise_error(ActiveRecord::LockWaitTimeout) { |error|
              assert { error.sql.include?("FOR UPDATE") }
            }
            raise ActiveRecord::Rollback
          end
        end
      ensure
        RowLockSpecSupport.remove_record(:RowLockTimeoutRecord)
      end
    end

    context "when MySQL or MariaDB blocks the whole lock table", if: %w[trilogy mysql2].include?(adapter) do
      it "raises instead of reporting the job as busy" do
        record = RowLockSpecSupport.define_record(:RowLockTimeoutRecord, @db_config.merge(variables: {lock_wait_timeout: 1}))
        processor = described_class.new(connection_class: record)
        processor.call(job: job) { Dry::Monads::Success(true) }

        lock_pool.with_connection do |connection|
          connection.execute("LOCK TABLES simple_batch_job_locks WRITE")
          expect { processor.call(job: job) { raise "must not run" } }.to raise_error(ActiveRecord::LockWaitTimeout)
        ensure
          connection.execute("UNLOCK TABLES")
        end
      ensure
        RowLockSpecSupport.remove_record(:RowLockTimeoutRecord)
      end
    end
  end
end
