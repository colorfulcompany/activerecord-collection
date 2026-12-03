# frozen_string_literal: true

require_relative "lib/simple_batch_job/version"

Gem::Specification.new do |spec|
  spec.name = "activerecord-simple-batch-job"
  spec.version = SimpleBatchJob::VERSION
  spec.authors = ["Colorfulcompany, Inc."]

  spec.summary = "Simple batch job management library using ActiveRecord and dry-operation."
  spec.description = "A library for managing batch jobs with execution records, concurrency control, and error handling, built on ActiveRecord and dry-operation. Supports both Rails and non-Rails environments."
  spec.homepage = "https://github.com/colorfulcompany/activerecord-collection"
  spec.required_ruby_version = ">= 3.1.0"

  spec.metadata["allowed_push_host"] = "https://rubygems.org"

  spec.metadata["homepage_uri"] = spec.homepage
  spec.metadata["source_code_uri"] = "https://github.com/colorfulcompany/activerecord-collection"
  spec.metadata["changelog_uri"] = "https://github.com/colorfulcompany/activerecord-collection/blob/main/simple-batch-job/CHANGELOG.md"

  # Specify which files should be added to the gem when it is released.
  # The `git ls-files -z` loads the files in the RubyGem that have been added into git.
  gemspec = File.basename(__FILE__)
  spec.files = IO.popen(%w[git ls-files -z], chdir: __dir__, err: IO::NULL) do |ls|
    ls.readlines("\x0", chomp: true).reject do |f|
      (f == gemspec || f == "moon.yml") ||
        f.start_with?(*%w[bin/ test/ spec/ features/ .git .github appveyor Gemfile tmp/ vendor/])
    end
  end
  spec.bindir = "exe"
  spec.executables = spec.files.grep(%r{\Aexe/}) { |f| File.basename(f) }
  spec.require_paths = ["lib"]

  spec.add_dependency "activerecord", ">= 6.0"
  spec.add_dependency "dry-operation", "~> 1.0"

  # For more information and examples about making a new gem, check out our
  # guide at: https://bundler.io/guides/creating_gem.html
end
