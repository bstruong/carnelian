# frozen_string_literal: true

module Carnelian
  module Monitoring
    # Rails.error subscriber → ntfy with rate limiting. Skips handled reports and
    # exceptions already covered by a recent Solid Queue failed-execution alert.
    class ErrorSubscriber
      def report(error, handled:, severity:, context:, source:)
        return if handled
        return if Carnelian::Notifications::NtfyService.recent_job_failure_fingerprint?(error)

        Carnelian::Notifications::NtfyService.notify_unhandled_exception!(
          error,
          severity: severity,
          source: source,
          context: context
        )
      rescue StandardError => e
        Rails.logger.error("[Carnelian::ErrorSubscriber] #{e.class}: #{e.message}")
      end
    end
  end
end
