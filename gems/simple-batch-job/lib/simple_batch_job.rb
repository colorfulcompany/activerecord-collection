# frozen_string_literal: true

require_relative "simple_batch_job/version"

module SimpleBatchJob
  # Maximum length of the string columns. Matches varchar(255) on MySQL /
  # MariaDB so every database accepts the same values.
  STRING_COLUMN_LIMIT = 255
end

Dir.glob(File.join(__dir__, "simple_batch_job/**/*.rb")).each { |f| require f }
