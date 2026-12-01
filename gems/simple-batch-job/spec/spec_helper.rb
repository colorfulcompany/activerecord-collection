# frozen_string_literal: true

require "yaml"
require "active_record"
require "rspec"
require "rspec/power_assert"

db_config = YAML.load_file(File.expand_path("../../db/config.yml", __FILE__))
ActiveRecord::Base.establish_connection(db_config[ENV["ENV"] || "test"])

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
require "simple_batch_job"

RSpec.configure do |config|
  RSpec::PowerAssert.example_assertion_alias :assert
  config.before(:suite) do
    load File.expand_path("../../db/schema.rb", __FILE__)
  end
  config.before(:each) do |example|
    next if example.metadata[:without_db_transaction]

    ActiveRecord::Base.connection.begin_transaction(joinable: false)
  end
  config.after(:each) do |example|
    next if example.metadata[:without_db_transaction]

    ActiveRecord::Base.connection.rollback_transaction
  end
end

RSpec::PowerAssert.verbose_successful_report = false
