# ActiveRecord Collection

Gems live under `gems/`. [Moon](https://moonrepo.dev/) discovers projects under
`gems/*` that have a `moon.yml`.

Install the Moon version pinned in `.prototools` (for example, with
`proto install moon`). Keep using your existing Ruby version manager; the gem
tasks use Ruby and Bundler from `PATH`.

```sh
moon query projects
moon run simple-batch-job:spec simple-batch-job:lint
```

`simple-batch-job:spec` uses SQLite. To run `simple-batch-job:spec-all-databases`,
start the database services first; see the [gem's testing guide](gems/simple-batch-job/TESTING.md).
Moon serializes the two spec tasks within one invocation because they regenerate
the same database configuration and schema files. Do not overlap separate Moon
or Rake spec invocations in the same checkout.

## CI

The GitHub Actions [Test workflow](.github/workflows/test.yml) runs on pushes to
`main`, `pull-req/**` and `hotfix/**`. Its `affected` job checks out the full
history and asks Moon which projects changed between the previous push
(`github.event.before`) and the pushed commit. Changes to shared configuration
(`.prototools`, `.moon/` or the Test workflow) affect every project. When the
base cannot be diffed (a new branch, a force push or a missing commit), every
project runs. Unaffected project jobs are skipped, including their Ruby setup
and database services.

The workflow currently tests `simple-batch-job` on Ruby 3.1–4.0 and runs its
`spec` and `lint` Moon tasks for each version. A separate Ruby 3.4 job runs the
all-databases spec with PostgreSQL, MySQL and MariaDB services.

The all-databases task has `runInCI: false` so Moon does not select it
automatically. The workflow explicitly runs it with
`moon exec <project>:spec-all-databases --ignore-ci-checks`.
