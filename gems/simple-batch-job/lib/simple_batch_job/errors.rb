module SimpleBatchJob
  class Error < StandardError; end

  class AlreadyCompleted < Error; end

  class SequenceNotDefined < Error; end

  class SequenceNameTooLong < Error; end

  class InvokingWithoutBlock < Error; end

  class ProceedWithoutOperationChunkBlock < Error; end

  class BasePathNotSpecified < Error; end

  class UnsupportedAdapter < Error; end

  class UnsafeLockConnection < Error; end
end
