# frozen_string_literal: true

require "spec_helper"
require "rake"
require "tmpdir"
require "simple_batch_job/tasks"

describe SimpleBatchJob::Tasks do
  around do |example|
    original_app = Rake.application
    Rake.application = Rake::Application.new
    SimpleBatchJob::Tasks.new
    Dir.mktmpdir do |dir|
      Dir.chdir(dir) { example.run }
    end
  ensure
    Rake.application = original_app
  end

  def install
    capture = StringIO.new
    $stdout = capture
    Rake::Task["simple_batch_job:install"].invoke
    capture.string
  rescue SystemExit
    raise "simple_batch_job:install aborted"
  ensure
    $stdout = STDOUT
  end

  def migration_names
    Dir.glob("db/migrate/*.rb").map { |path| File.basename(path).sub(/^\d+_/, "") }.sort
  end

  let(:gem_migration_names) do
    Dir.glob(File.expand_path("../db/migrate/*.rb", __dir__)).map { |path| File.basename(path).sub(/^\d+_/, "") }.sort
  end

  it "copies only migrations not yet installed" do
    FileUtils.mkdir_p("db/migrate")
    File.write("db/migrate/20250101000000_create_batch_jobs.rb", "")

    install

    assert { migration_names == gem_migration_names }
    assert { File.read("db/migrate/20250101000000_create_batch_jobs.rb") == "" }
  end

  it "copies nothing when every migration is installed" do
    install
    Rake::Task["simple_batch_job:install"].reenable

    output = install

    assert { migration_names == gem_migration_names }
    assert { output.include?("already installed") }
  end
end
