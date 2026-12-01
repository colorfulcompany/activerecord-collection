module SimpleBatchJob
  #
  # Contract of job processors, which wrap job execution with exclusive control.
  #
  # Include this module and implement #call and #running?.
  #
  #   * exclusion is per job class (subclass of JobBase), identified by job.guardfile
  #     - job classes sharing the same guardfile are treated as the same job
  #   * #call does not wait for a held job lock; connection checkout or other setup may wait
  #     - acquired: yields the job and returns the block's result
  #     - busy: returns Failure(String) without yielding, so no JobExecution is created
  #     - the lock must be released even when the block raises
  #   * #running? tests whether the job lock is currently unavailable
  #   * how far the exclusion reaches (same host, same database, ...) depends on
  #     each implementation
  #
  module JobProcessor
    #
    # @param [JobBase] job - instance of JobBase subclass
    # @yield [job] all code with operation and ActiveRecord recording and more
    # @yieldparam [JobBase] job - instance of Job subclass
    # @yieldreturn [Dry::Monads::Result<untyped>]
    # @return [Dry::Monads::Result<untyped>] block's result, or Failure(String) when busy
    #
    def call(job:, &block)
      raise NotImplementedError, "#{self.class}#call is not implemented"
    end

    #
    # @param [JobBase] job - instance of JobBase subclass
    # @return [boolish]
    #
    def running?(job:)
      raise NotImplementedError, "#{self.class}#running? is not implemented"
    end
  end
end
