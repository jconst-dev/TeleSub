# Short transactions with a bounded retry for transient lock conflicts.
# Callers must re-validate state inside the block (after taking row locks);
# a check made before the transaction is never trusted.
module Transactional
  RETRYABLE = [ ActiveRecord::Deadlocked, ActiveRecord::SerializationFailure, ActiveRecord::LockWaitTimeout ].freeze
  MAX_ATTEMPTS = 3

  module_function

  def run(&block)
    attempts = 0
    begin
      attempts += 1
      ActiveRecord::Base.transaction(requires_new: ActiveRecord::Base.connection.transaction_open?, &block)
    rescue *RETRYABLE
      raise if attempts >= MAX_ATTEMPTS || ActiveRecord::Base.connection.transaction_open?

      sleep(0.02 * attempts)
      retry
    end
  end
end
