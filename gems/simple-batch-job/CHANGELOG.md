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
