## [Unreleased]

### Fixed

- `JobBase#incompleted?` and `JobBase#last_got_event` now look at the job's own latest execution instead of the latest event across all jobs, so reentrant runs no longer resume from another job's progress
- `JobExecution#completed?` checks for a `completed` event within the execution
- completion checks no longer build `IN (... LIMIT 1)` subqueries, which MySQL / MariaDB reject

### Removed

- `JobEvent.latest`, `JobEvent.completed`, `JobEvent.not_completed`, `JobExecution.not_completed` and `JobBase.not_completed` scopes

## [0.1.0] - 2025-09-09

- release

## [0.0.0] - 2025-08-19

- concept
