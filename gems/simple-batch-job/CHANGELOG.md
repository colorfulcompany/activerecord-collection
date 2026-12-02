## [0.2.2] - 2026-12-02

### Fixed

- `JobExecution#current_event` returns nil instead of raising `NoMethodError` when the execution has no events. Previously, if the latest execution of a job had no events (e.g. the process died before recording `invoked`), `JobBase#last_got_event` raised and every later `Organizer.new` for that job failed

## [0.2.1] - 2026-12-01

### Added

- `RowLockJobProcessor` for cross-host job exclusion on PostgreSQL, MySQL, and MariaDB. It is the default on those adapters; SQLite retains the file-lock default. An explicit processor overrides the default.

## [0.2.0] - 2026-12-01

### Added

- Support SQLite, PostgreSQL, MySQL and MariaDB for job persistence. CI verifies PostgreSQL 17, MySQL 8.4 and MariaDB 11.4 alongside SQLite. Concurrency control remains file-based with `MutexFileJobProcessor`; database support does not add DB-backed or cross-host locking
- Add local and CI workflows for running the specs against all supported databases

### Changed

- Names in `sequence`, `JobEvent#name`, `JobError#process` and `JobBase#description` are limited to 255 characters on every database, matching `varchar(255)` on MySQL / MariaDB. `sequence=` raises `SimpleBatchJob::SequenceNameTooLong` when the job class is defined, before any execution; the others fail validation on save

### Fixed

- Add a migration that changes `simple_batch_job_errors.content` and `simple_batch_job_events.message` to `text` (MySQL / MariaDB: `MEDIUMTEXT`), and `created_at` on executions, events and errors to datetime precision 6. On MySQL / MariaDB these were `varchar(255)`, which rejected long error content such as backtraces, and second-precision `DATETIME`. Run `simple_batch_job:install` and migrate to apply it
- `simple_batch_job:install` copies only migrations not yet in `db/migrate` instead of copying every migration again

## [0.1.2] - 2026-11-30

### Fixed

- `JobBase#incompleted?` and `JobBase#last_got_event` now look at the job's own latest execution instead of the latest event across all jobs, so reentrant runs no longer resume from another job's progress
- `JobExecution#completed?` checks for a `completed` event within the execution
- completion checks no longer build `IN (... LIMIT 1)` subqueries, which MySQL / MariaDB reject
- `JobExecution#current_event` breaks `created_at` ties by event id. Events with identical `created_at` values previously came back in an undefined order, so an earlier event could be taken as the current one; this was most likely on MySQL, where `DATETIME` columns default to second precision

### Removed

- `JobEvent.latest`, `JobEvent.completed`, `JobEvent.not_completed`, `JobExecution.not_completed` and `JobBase.not_completed` scopes

## [0.1.1]

- fix(simple-batch-job): make SimpleBatchJob#type to unique

## [0.1.0] - 2025-09-09

- release

## [0.0.0] - 2025-08-19

- concept
