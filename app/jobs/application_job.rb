# frozen_string_literal: true

class ApplicationJob < ActiveJob::Base
  # Automatically retry jobs that encountered a deadlock
  # retry_on ActiveRecord::Deadlocked

  # Most jobs are safe to ignore if the underlying records are no longer available
  # discard_on ActiveJob::DeserializationError

  # Clear failed-job ntfy streak after a successful run of this job class.
  around_perform do |job, block|
    block.call
    Carnelian::Notifications::NtfyService.clear_failed_job_alert!(job.class.name)
  end
end
