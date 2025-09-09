# frozen_string_literal: true

require_relative "simple_batch_job/version"

module SimpleBatchJob
end

Dir.glob(File.join(__dir__, "simple_batch_job/**/*.rb")).each { |f| require f }
