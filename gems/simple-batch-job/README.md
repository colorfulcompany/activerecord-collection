
# SimpleBatchJob

A library that uses ActiveRecord and dry-operation to control batch jobs, record their execution as events, and enable resumption if necessary.

## Install

### Gemfile

Add the following to your Gemfile:

```ruby
gem "activerecord-simple-batch-job",
  git: "https://github.com/colorfulcompany/activerecord-collection",
  glob: "simple-batch-job/*.gemspec"
```

Then run `bundle install`.

### Migration

1. Add the following to your Rakefile:

```ruby
require "simple_batch_job/tasks"
SimpleBatchJob::Tasks.new(verbose: true) # Enable verbose if needed
```

2. Run `bundle exec rake simple_batch_job:install`
3. Run the generated migrations with ActiveRecord.

#### Database Schema

- `simple_batch_jobs`: Stores batch job types
- `simple_batch_job_executions`: Stores execution records
- `simple_batch_job_events`: Stores events for each step
- `simple_batch_job_errors`: Stores detailed error info on failure
- `simple_batch_job_locks`: Stores lock keys for `RowLockJobProcessor`

### Supported Databases

The persistence layer is tested with SQLite, PostgreSQL 17, MySQL 8.4 and MariaDB 11.4. Install the ActiveRecord adapter for the database used by your application.

See [Exclusive Control Across Multiple Hosts](#exclusive-control-across-multiple-hosts) for the default lock processor and how to override it.

## Features

1. **Store batch job types and execution records in DB**
   - Define job types, record execution history and event history
   - Enables tracking and debugging of execution status
   - Detailed error recording on failure

2. **Describe actual processing with Operation**
   - Define batch processing based on Dry::Operation
   - Manage progress step by step

3. **Concurrent execution control**
   - Database locks on supported servers and file locks on SQLite

## Basic Usage

### 1. Define a Batch Job ActiveRecord Class

Keep the job class name, including any namespace, to 255 characters or fewer. MySQL and MariaDB reject names of 256 characters or more when saving the job.

```ruby
class SampleBatch < SimpleBatchJob::JobBase
  # Define the sequence of steps to execute
  self.sequence = [:received_webhook, :processed_data]

  # Optional: Specify guard file name (default is underscored class name)
  self.guardfile = "sample_batch_guard"
end
```

### 2. Define an Operation Class

Describe process unit as event with proceed! block.

```ruby
class SampleOperation < SimpleBatchJob::OperationBase
  def call(data:)
    proceed! do # :receivr_webhook
      step process_webhook(data)
    end

    proceed! do # :processed_data
      step process_data(data)
    end

    ..
  end
end
```

### 3. Execute a Batch Job

```ruby
# Basic execution
result = SampleOperation.execute(
  job_class: SampleBatch,
  data: { key: "value" }
)

if result.success?
  execution = result.value!
  puts "Job completed: #{execution.completed?}"
else
  puts "Job failed"
end
```

## Advanced Features

### Exclusive Control Across Multiple Hosts

By default, jobs on PostgreSQL, MySQL, or MariaDB use `RowLockJobProcessor` to coordinate workers that share the job's database. MySQL and MariaDB require an InnoDB lock table. Jobs on SQLite use `MutexFileJobProcessor`.

Row locks require PostgreSQL 9.5+, MySQL 8.0.1+, or MariaDB 10.6+. Size the job's connection pool for its normal database work plus one connection per running job and spare connections for lock checks.

An explicitly configured `RowLockJobProcessor.new` also uses the job model's connection pool. Pass `connection_class:` to use a different pool for locking.

To use file locks instead, even with a database server, configure the operation explicitly:

```ruby
SampleOperation.job_processor = SimpleBatchJob::MutexFileJobProcessor.new
```

Outside Rails, pass `base_path:` when configuring `MutexFileJobProcessor`. Use the same lock processor on all workers that handle the same job. Row-lock workers must share the lock table, namespace, and job `guardfile`; file-lock workers must share the lock files.

### Reentrant Execution

You can resume a failed job from where it left off:

```ruby
SampleOperation.execute(job_class: SampleBatch, data: data, reentrant: true)
```

On subsequent executions, interpret the previously successful event and skip the proceed! block. Success is recorded in the event with a skip message.

However, to actually make a job resumable, you need to properly save its intermediate state and structure the operation so it can resume from that saved state.

### Check Execution Status

```ruby
# Check if job is running
if SampleOperation.running?(job_class: SampleBatch)
  puts "Job is currently running"
end

# Check execution history
job = SampleBatch.create_or_find(type: SampleBatch.to_s)
job.executions.each do |execution|
  puts "Current event: #{execution.current_event}"
  puts "Completed: #{execution.completed?}"

  # Check failure info
  if execution.error
    puts "Failed at process: #{execution.error.process}"
    puts "Error content: #{execution.error.content}"
  end
end
```

### Get Failure Information

Errors and failures during batch job execution are recorded in detail:

```ruby
# Example of a failing Operation
class FailingOperation < SimpleBatchJob::OperationBase
  def call(data:)
    proceed! do
      step validate_data(data)
    end

    proceed! do
      # Intentionally raise an error
      raise StandardError.new("Processing failed")
    end
  end

  private

  def validate_data(data)
    return Failure("Invalid data") unless data&.present?
    Success(data)
  end
end

# Execute and check failure info
result = FailingOperation.execute(job: SampleBatch, data: nil)

if result.failure?
  execution = result.failure

  # Check execution result
  puts "Execution failed: #{execution.result.failure}"

  # Check error details
  if execution.error
    puts "Failed process: #{execution.error.process}"
    puts "Error content: #{execution.error.content}"
  end

  # Check event history
  execution.events.order(:created_at).each do |event|
    puts "Event: #{event.name}, Message: #{event.message}"
  end
end
```

### Error Handling

This library does not raise any exceptions in production environments. You should use PubSub to connect to the monitoring system.

```ruby
ActiveSupport::Notifications.subscribe("simple_batch_job.exception") do |ex|
  ..
end
result = SampleOperation.execute(job_class: SampleBatch, data: data)
```

## Development

See [TESTING.md](TESTING.md) for the database test workflow. SQLite is the default:

```sh
bundle exec rake spec
```
