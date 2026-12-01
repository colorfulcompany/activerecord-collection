require "active_record"
require "digest"
require "dry/monads"
require "json"
require_relative "errors"
require_relative "job_processor"

module SimpleBatchJob
  #
  # JobProcessor using a row lock on a dedicated database connection.
  #
  # Processes using the same database, namespace and job.guardfile exclude
  # each other. guardfile is only an identifier; no file is created.
  #
  # PostgreSQL 9.5+, MySQL 8.0.1+ and MariaDB 10.6+ are supported. MySQL and
  # MariaDB require InnoDB for the lock table; the processor does not check it.
  # Lock rows persist after release and must not be changed while workers are
  # using the table. Row existence is not a running indicator.
  #
  # The lock transaction spans the job, but the job and its execution records
  # use their normal connections. If the lock connection dies, the database
  # releases the lock without stopping the job or undoing its side effects.
  # A lock connection error does not imply the job is safe to retry.
  #
  # @see JobProcessor
  #
  class RowLockJobProcessor
    include JobProcessor
    include Dry::Monads[:result]

    DEFAULT_NAMESPACE = "simple_batch_job"
    LOCK_TABLE = "simple_batch_job_locks"
    POSTGRESQL_ADAPTERS = %w[PostgreSQL].freeze
    MYSQL_ADAPTERS = %w[Mysql2 Trilogy].freeze
    # Seconds to wait when inserting a row that another session may hold locked
    MYSQL_INSERT_LOCK_WAIT_TIMEOUT = 1
    private_constant :LOCK_TABLE, :POSTGRESQL_ADAPTERS, :MYSQL_ADAPTERS, :MYSQL_INSERT_LOCK_WAIT_TIMEOUT

    class BlockRollback < StandardError; end
    private_constant :BlockRollback

    #
    # @param [Class<ActiveRecord::Base> | nil] connection_class - overrides the job model's connection pool for locking
    # @param [String | nil] namespace - separates locks within the same database
    #
    def initialize(connection_class: nil, namespace: nil)
      @connection_class = connection_class
      @namespace = namespace
    end

    #
    # @return [String]
    #
    def namespace
      @namespace ||
        if defined?(Rails) && Rails.respond_to?(:application) && Rails.application
          Rails.application.class.module_parent_name.underscore
        else
          DEFAULT_NAMESPACE
        end
    end

    #
    # @param [JobBase] job
    # @return [String] SHA-256 digest of the namespace and job identifier
    #
    def lock_key(job:)
      Digest::SHA256.hexdigest(JSON.generate([namespace, job.guardfile]))
    end

    #
    # @param [JobBase] job
    # @yield [job] all code with operation and ActiveRecord recording and more
    # @yieldparam [JobBase] job
    # @yieldreturn [Dry::Monads::Result<untyped>]
    # @return [Dry::Monads::Result<untyped>]
    # @raise [UnsupportedAdapter, UnsafeLockConnection]
    #
    def call(job:, &block)
      with_lock(job: job, busy: Failure("#{job.class} busy, skipped."), create_row: true) do
        block.call(job: job)
      end
    end

    #
    # @param [JobBase] job
    # @return [boolish]
    # @raise [UnsupportedAdapter, UnsafeLockConnection]
    #
    # This point-in-time probe briefly takes the same lock as #call. A probe
    # can make a concurrent call report busy even though no job is executing.
    def running?(job:)
      with_lock(job: job, busy: true, create_row: false) { false }
    end

    private

    # ActiveRecord manages connections and quoting, but it does not make row
    # locking database-agnostic. FOR UPDATE SKIP LOCKED, fail-fast handling of
    # lock waits and inserts that ignore duplicates differ by database, so this
    # class branches on the adapter. Solid Queue likewise passes SKIP LOCKED as
    # raw SQL and tests each database. Verify changes against every supported
    # database, not only SQLite.

    def with_lock(job:, busy:, create_row:)
      pool = (@connection_class || job.class).connection_pool
      connection = pool.checkout

      begin
        verify_supported_adapter!(connection)
        if connection.open_transactions.positive? || pool.active_connection? == connection
          raise UnsafeLockConnection, "the lock connection must be separate and outside any transaction"
        end
        verify_dedicated_connection!(pool, connection)

        table = connection.quote_table_name(LOCK_TABLE)
        column = connection.quote_column_name("lock_key")
        key = connection.quote(lock_key(job: job))
        ensure_lock_row!(connection, table, column, key) if create_row

        begin
          connection.transaction do
            # Fail fast instead of waiting behind a table-level lock (PostgreSQL only).
            connection.execute("LOCK TABLE #{table} IN ROW SHARE MODE NOWAIT") if postgresql?(connection)
            query = "SELECT 1 FROM #{table} WHERE #{column} = #{key}"
            rows = connection.exec_query("#{query} FOR UPDATE SKIP LOCKED")
            # Distinguish a locked row from a missing row without masking database errors.
            if rows.empty? && !connection.exec_query(query).empty?
              busy
            else
              raise Error, "lock row disappeared for #{job.class}" if create_row && rows.empty?

              begin
                yield
              rescue ActiveRecord::Rollback => error
                raise BlockRollback, "job raised ActiveRecord::Rollback", cause: error
              end
            end
          end
        rescue BlockRollback => error
          raise error.cause
        end
      ensure
        checkin_if_managed(pool, connection)
      end
    end

    def postgresql?(connection)
      POSTGRESQL_ADAPTERS.include?(connection.adapter_name)
    end

    def verify_supported_adapter!(connection)
      return if postgresql?(connection)

      if MYSQL_ADAPTERS.include?(connection.adapter_name)
        # FOR UPDATE SKIP LOCKED is required.
        minimum = connection.mariadb? ? "10.6.0" : "8.0.1"
        return if connection.database_version >= minimum

        raise UnsupportedAdapter, "RowLockJobProcessor requires #{connection.mariadb? ? "MariaDB" : "MySQL"} #{minimum} or later"
      end

      raise UnsupportedAdapter, "#{connection.adapter_name} is not supported by RowLockJobProcessor"
    end

    def verify_dedicated_connection!(pool, connection)
      # A pinned pool can return the same connection even after its transaction ends.
      # Probes are temporary, but concurrent calls can need several extra pool slots.
      probe = pool.checkout
      begin
        if probe.equal?(connection)
          raise UnsafeLockConnection, "the connection pool returned a shared lock connection"
        end
      ensure
        checkin_if_managed(pool, probe) unless probe.equal?(connection)
      end
    end

    def checkin_if_managed(pool, connection)
      # A failed transaction can remove its connection from the pool.
      # Keep the membership check and checkin atomic using ActiveRecord's lock order.
      connection.lock.synchronize do
        pool.synchronize do
          pool.checkin(connection) if pool.connections.include?(connection)
        end
      end
    end

    def ensure_lock_row!(connection, table, column, key)
      query = "SELECT 1 FROM #{table} WHERE #{column} = #{key}"
      return unless connection.exec_query(query).empty?

      if postgresql?(connection)
        connection.execute("INSERT INTO #{table} (#{column}) VALUES (#{key}) ON CONFLICT (#{column}) DO NOTHING")
      else
        insert_mysql_lock_row!(connection, table, column, key, query)
      end
    end

    def insert_mysql_lock_row!(connection, table, column, key, query)
      # InnoDB locks a duplicate row on insert, so a row created and locked by another
      # session just now would make this wait for that whole job. Wait briefly instead.
      previous = Integer(connection.select_value("SELECT @@SESSION.innodb_lock_wait_timeout"))
      connection.execute("SET SESSION innodb_lock_wait_timeout = #{MYSQL_INSERT_LOCK_WAIT_TIMEOUT}")
      begin
        connection.execute("INSERT INTO #{table} (#{column}) VALUES (#{key}) ON DUPLICATE KEY UPDATE #{column} = #{column}")
      rescue ActiveRecord::LockWaitTimeout
        # The committed row exists; the row lock below decides whether the job is busy.
        raise if connection.exec_query(query).empty?
      ensure
        connection.execute("SET SESSION innodb_lock_wait_timeout = #{previous}")
      end
    end
  end
end
