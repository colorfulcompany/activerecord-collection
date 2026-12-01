# Testing

Run commands in this directory (`gems/simple-batch-job`).

## SQLite

SQLite is the default and does not need a database server:

```sh
bundle exec rake spec
```

This is equivalent to `bundle exec rake spec:db:sqlite`.

## PostgreSQL, MySQL and MariaDB

The local server helper uses Homebrew's `postgresql@17`, `mysql@8.4` and
`mariadb@11.4` by default. Start all three servers with disposable data:

```sh
bin/database-servers start
```

Run one database or the full suite in sequence:

```sh
bundle exec rake spec:db:postgresql
bundle exec rake spec:db:mysql
bundle exec rake spec:db:mariadb
bundle exec rake spec:db:all
```

Each task generates `db/config.yml`, creates and migrates the `test` database,
then runs RSpec in a child process. The task removes `db/schema.rb` to prevent
a schema dump from another adapter from being loaded. Non-SQLite tasks restore
the SQLite config on success, failure, or interruption. A database server that
isn't running causes its task to fail.

Use disposable test databases: the specs reload the schema with
`force: :cascade`.

Stop the servers and delete their disposable data when finished:

```sh
bin/database-servers stop
```

## Lint

```sh
bundle exec standardrb
```
