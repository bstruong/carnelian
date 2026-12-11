# frozen_string_literal: true

# Failed Solid Queue executions → ntfy (one alert per job-class streak).
# Rails.error unhandled reports → ntfy (rate-limited). Job-failure fingerprints
# suppress a duplicate Rails.error ping for the same exception briefly.
Rails.application.config.to_prepare do
  next unless defined?(SolidQueue::FailedExecution)
  next if SolidQueue::FailedExecution.respond_to?(:carnelian_failed_job_alert_hook?)

  SolidQueue::FailedExecution.class_eval do
    def self.carnelian_failed_job_alert_hook?
      true
    end

    after_create_commit :carnelian_notify_failed_job

    private

    def carnelian_notify_failed_job
      Carnelian::Notifications::NtfyService.notify_failed_job!(self)
    rescue StandardError => e
      Rails.logger.error("[Carnelian] failed-job ntfy hook error: #{e.class}: #{e.message}")
    end
  end
end

Rails.application.config.after_initialize do
  Rails.error.subscribe(Carnelian::Monitoring::ErrorSubscriber.new)
end
