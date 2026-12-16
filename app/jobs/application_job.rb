class ApplicationJob < ActiveJob::Base
  retry_on ActiveRecord::Deadlocked, ActiveRecord::LockWaitTimeout, wait: :polynomially_longer, attempts: 5
  discard_on ActiveJob::DeserializationError

  around_perform do |job, block|
    Rails.logger.tagged("job=#{job.class.name}", "job_id=#{job.job_id}") { block.call }
  end
end
