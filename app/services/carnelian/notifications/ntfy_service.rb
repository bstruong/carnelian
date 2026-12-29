# frozen_string_literal: true

require "faraday"

module Carnelian
  module Notifications
    class NtfyService
      INFERENCE_ALERT_CACHE_KEY = "carnelian:inference_unreachable_notified"
      FAILED_JOB_ALERT_CACHE_PREFIX = "carnelian:failed_job_notified:"
      UNHANDLED_EXCEPTION_CACHE_PREFIX = "carnelian:unhandled_exception:"
      JOB_FAILURE_FINGERPRINT_PREFIX = "carnelian:job_failure_fp:"
      UNHANDLED_EXCEPTION_RATE_LIMIT = 15.minutes
      JOB_FAILURE_FINGERPRINT_TTL = 2.minutes

      class << self
        attr_accessor :sent_notifications

        def notify_triage!(triage_record)
          @sent_notifications ||= []

          account = triage_record.email_account
          msg = triage_record.email_message
          ntfy_url = account.settings_data["ntfy_url"].presence || ENV["NTFY_URL"]

          priority = case triage_record.urgency
          when "P1" then 5
          when "P2" then 4
          when "P3" then 3
          else 2
          end

          tags = []
          tags << "rotating_light" if triage_record.urgency == "P1"
          tags << "warning" if triage_record.category == "phishing_threat"
          tags << "email" if tags.empty?

          payload = {
            topic: ntfy_url&.split("/")&.last || "carnelian-email",
            title: "[#{triage_record.urgency}] #{account.name}: #{msg.subject.truncate(50)}",
            message: "From: #{msg.sender}\nSummary: #{triage_record.summary}\nSuggested: #{triage_record.suggested_labels_data.join(', ')}",
            priority: priority,
            tags: tags,
            actions: [
              {
                action: "view",
                label: "Review in Carnelian",
                url: "#{ENV.fetch('APP_HOST', 'http://127.0.0.1:3000')}/#review-#{triage_record.id}"
              }
            ]
          }

          @sent_notifications << payload
          dispatch!(ntfy_url, payload)
          payload
        end

        # One alert per failure streak. No-op when NTFY_URL is unset.
        def notify_sync_failure!(account)
          @sent_notifications ||= []
          return if account.sync_failure_notified_at.present?

          ntfy_url = account.settings_data["ntfy_url"].presence || ENV["NTFY_URL"].presence
          return if ntfy_url.blank?

          payload = {
            topic: ntfy_url.split("/").last || "carnelian-email",
            title: "Carnelian sync failed: #{account.email}",
            message: "#{account.last_sync_error.to_s.truncate(280).presence || 'Unknown sync error'}\nAccount: #{account.email}",
            priority: 4,
            tags: [ "warning", "email" ],
            actions: [ { action: "view", label: "Open email accounts", url: "#{ENV.fetch('APP_HOST', 'http://127.0.0.1:3000')}/email_accounts" } ]
          }

          @sent_notifications << payload
          if dispatch!(ntfy_url, payload)
            account.update!(sync_failure_notified_at: Time.current)
          end
          payload
        end

        # End the failure streak so a later outage can alert again.
        def clear_sync_failure_alert!(account)
          return if account.sync_failure_notified_at.blank?

          account.update!(sync_failure_notified_at: nil)
        end

        # One alert per failed Gmail date-range backfill. No-op when NTFY_URL is unset.
        def notify_backfill_failure!(backfill)
          @sent_notifications ||= []
          return if backfill.failure_notified_at.present?

          account = backfill.email_account
          ntfy_url = account.settings_data["ntfy_url"].presence || ENV["NTFY_URL"].presence
          return if ntfy_url.blank?

          payload = {
            topic: ntfy_url.split("/").last || "carnelian-email",
            title: "Carnelian backfill failed: #{account.email}",
            message: "#{backfill.last_error.to_s.truncate(240).presence || "Unknown backfill error"}\n" \
                     "Range: #{backfill.start_on}..#{backfill.end_on || "open"} · #{backfill.summary_line}",
            priority: 4,
            tags: [ "warning", "email" ],
            actions: [ { action: "view", label: "Open email accounts", url: "#{ENV.fetch("APP_HOST", "http://127.0.0.1:3000")}/email_accounts" } ]
          }

          @sent_notifications << payload
          if dispatch!(ntfy_url, payload)
            backfill.update!(failure_notified_at: Time.current)
          end
          payload
        end

        def clear_backfill_failure_alert!(backfill)
          return if backfill.failure_notified_at.blank?

          backfill.update!(failure_notified_at: nil)
        end

        # Loud alert when a Gmail label write is blocked. No mailbox content.
        def notify_gmail_label_blocked!(account_id:, method_name:)
          @sent_notifications ||= []
          ntfy_url = ENV["NTFY_URL"].presence
          payload = {
            topic: ntfy_url&.split("/")&.last || "carnelian-email",
            title: "Carnelian blocked a Gmail label write",
            message: "method=#{method_name} account_id=#{account_id}",
            priority: 5,
            tags: [ "rotating_light", "warning" ]
          }
          @sent_notifications << payload
          dispatch!(ntfy_url, payload) if ntfy_url.present? || Rails.env.test?
          payload
        end

        # One alert while local LLM is down. No-op when NTFY_URL is unset.
        def notify_inference_unreachable!(endpoint: Carnelian::Inference::Client.resolved_base_url)
          @sent_notifications ||= []
          return if inference_unreachable_notified?

          ntfy_url = ENV["NTFY_URL"].presence
          return if ntfy_url.blank?

          payload = {
            topic: ntfy_url.split("/").last || "carnelian-email",
            title: "Carnelian inference unreachable",
            message: "Local LLM at #{endpoint} is unreachable. Enrichments are skipped until JARVIS is awake.\nWake: deploy/k8s/README.md (jarvis-session.sh begin carnelian).",
            priority: 4,
            tags: [ "warning", "robot" ],
            actions: [ { action: "view", label: "Open Carnelian", url: ENV.fetch("APP_HOST", "http://127.0.0.1:3000") } ]
          }

          @sent_notifications << payload
          if dispatch!(ntfy_url, payload)
            mark_inference_unreachable_notified!
          end
          payload
        end

        # Clear so a later outage can alert again.
        def clear_inference_unreachable_alert!
          @inference_unreachable_notified = false
          Rails.cache.delete(INFERENCE_ALERT_CACHE_KEY)
        end

        # One alert per job-class failure streak when a Solid Queue FailedExecution is created.
        # No-op when NTFY_URL is unset.
        def notify_failed_job!(failed_execution)
          @sent_notifications ||= []
          job = failed_execution.respond_to?(:job) ? failed_execution.job : nil
          class_name = job&.class_name.presence || "UnknownJob"
          return if failed_job_notified?(class_name)

          ntfy_url = ENV["NTFY_URL"].presence
          return if ntfy_url.blank?

          error_text = failed_execution_error_text(failed_execution)
          payload = {
            topic: ntfy_url.split("/").last || "carnelian-email",
            title: "Carnelian job failed: #{class_name}",
            message: "#{error_text}\nQueue: #{job&.queue_name || "unknown"} · Open /jobs to inspect.",
            priority: 4,
            tags: [ "warning", "hammer_and_wrench" ],
            actions: [ { action: "view", label: "Open Mission Control", url: "#{ENV.fetch("APP_HOST", "http://127.0.0.1:3000")}/jobs" } ]
          }

          @sent_notifications << payload
          if dispatch!(ntfy_url, payload)
            mark_failed_job_notified!(class_name)
            mark_job_failure_fingerprint!(failed_execution)
          end
          payload
        end

        # End the failure streak so a later failure of this job class can alert again.
        def clear_failed_job_alert!(class_name)
          key = failed_job_cache_key(class_name)
          @failed_job_notified&.delete(key)
          Rails.cache.delete(key)
        end

        # True when a FailedExecution alert for this exception was just sent (suppress Rails.error double-ping).
        def recent_job_failure_fingerprint?(error)
          return false if error.nil?

          key = job_failure_fingerprint_key(error.class.name, error.message.to_s)
          return true if Rails.cache.read(key).present?

          @job_failure_fingerprints ||= {}
          return false unless @job_failure_fingerprints[key]

          # null_store (tests): process stamp only.
          Rails.env.test?
        end

        # Rate-limited unhandled exception alert (Rails.error subscriber). No-op when NTFY_URL unset.
        def notify_unhandled_exception!(error, severity: :error, source: "application", context: {})
          @sent_notifications ||= []
          return if recent_job_failure_fingerprint?(error)

          fingerprint = unhandled_exception_fingerprint(error, source)
          return if unhandled_exception_rate_limited?(fingerprint)

          ntfy_url = ENV["NTFY_URL"].presence
          return if ntfy_url.blank?

          payload = {
            topic: ntfy_url.split("/").last || "carnelian-email",
            title: "Carnelian exception: #{error.class}",
            message: "#{error.message.to_s.truncate(240)}\nseverity=#{severity} source=#{source}" \
                     "#{context.present? ? " context=#{context.keys.join(",")}" : ""}",
            priority: severity.to_s == "error" ? 5 : 4,
            tags: [ "rotating_light", "bug" ],
            actions: [ { action: "view", label: "Open Carnelian", url: ENV.fetch("APP_HOST", "http://127.0.0.1:3000") } ]
          }

          @sent_notifications << payload
          if dispatch!(ntfy_url, payload)
            mark_unhandled_exception_notified!(fingerprint)
          end
          payload
        end

        def clear_unhandled_exception_alerts!
          @unhandled_exception_notified = {}
          @job_failure_fingerprints = {}
        end

        private

        def failed_execution_error_text(failed_execution)
          if failed_execution.respond_to?(:exception_class) && failed_execution.exception_class.present?
            "#{failed_execution.exception_class}: #{failed_execution.message.to_s.truncate(200)}"
          elsif failed_execution.respond_to?(:error) && failed_execution.error.present?
            failed_execution.error.to_s.truncate(240)
          else
            "Unknown job error"
          end
        end

        def failed_job_cache_key(class_name)
          "#{FAILED_JOB_ALERT_CACHE_PREFIX}#{class_name}"
        end

        def failed_job_notified?(class_name)
          key = failed_job_cache_key(class_name)
          return true if Rails.cache.read(key).present?

          # Process stamp is test-only (null_store cannot persist the TTL entry).
          return false unless Rails.env.test?

          @failed_job_notified&.[](key)
        end

        def mark_failed_job_notified!(class_name)
          key = failed_job_cache_key(class_name)
          @failed_job_notified ||= {}
          @failed_job_notified[key] = true
          Rails.cache.write(key, Time.current.iso8601, expires_in: 24.hours)
        end

        def mark_job_failure_fingerprint!(failed_execution)
          exception_class = if failed_execution.respond_to?(:exception_class)
            failed_execution.exception_class
          end
          message = if failed_execution.respond_to?(:message)
            failed_execution.message.to_s
          else
            ""
          end
          return if exception_class.blank?

          key = job_failure_fingerprint_key(exception_class, message)
          @job_failure_fingerprints ||= {}
          @job_failure_fingerprints[key] = true
          Rails.cache.write(key, Time.current.iso8601, expires_in: JOB_FAILURE_FINGERPRINT_TTL)
        end

        def job_failure_fingerprint_key(exception_class, message)
          digest = Digest::SHA256.hexdigest("#{exception_class}:#{message.to_s.truncate(80)}")
          "#{JOB_FAILURE_FINGERPRINT_PREFIX}#{digest}"
        end

        def unhandled_exception_fingerprint(error, source)
          "#{source}:#{error.class}:#{error.message.to_s.truncate(80)}"
        end

        def unhandled_exception_rate_limited?(fingerprint)
          key = "#{UNHANDLED_EXCEPTION_CACHE_PREFIX}#{Digest::SHA256.hexdigest(fingerprint)}"
          return true if Rails.cache.read(key).present?

          # Process stamp is test-only (null_store cannot persist the TTL entry).
          return false unless Rails.env.test?

          @unhandled_exception_notified&.[](key)
        end

        def mark_unhandled_exception_notified!(fingerprint)
          key = "#{UNHANDLED_EXCEPTION_CACHE_PREFIX}#{Digest::SHA256.hexdigest(fingerprint)}"
          @unhandled_exception_notified ||= {}
          @unhandled_exception_notified[key] = true
          Rails.cache.write(key, Time.current.iso8601, expires_in: UNHANDLED_EXCEPTION_RATE_LIMIT)
        end

        def inference_unreachable_notified?
          # Prefer cache so process-local stamp cannot outlive the TTL on a long-lived worker.
          return true if Rails.cache.read(INFERENCE_ALERT_CACHE_KEY).present?
          return false unless @inference_unreachable_notified

          # null_store (tests) has no cache persistence — fall back to the process stamp.
          @inference_unreachable_notified
        end

        def mark_inference_unreachable_notified!
          @inference_unreachable_notified = true
          # Short TTL so a later outage can alert again even if no enrich ran after recovery.
          Rails.cache.write(INFERENCE_ALERT_CACHE_KEY, Time.current.iso8601, expires_in: 2.hours)
        end

        # Returns true when the notification was accepted (or skipped in test).
        def dispatch!(ntfy_url, payload)
          return true if Rails.env.test?
          return false if ntfy_url.blank?

          headers = { "Content-Type" => "application/json" }
          token = ENV["NTFY_TOKEN"].presence
          headers["Authorization"] = "Bearer #{token}" if token
          response = Faraday.post(ntfy_url, payload.to_json, headers)
          return true if response.status.between?(200, 299)

          Rails.logger.error("[Carnelian::NtfyService] ntfy HTTP #{response.status}")
          false
        rescue StandardError => e
          Rails.logger.error("[Carnelian::NtfyService] Failed to dispatch push notification: #{e.message}")
          false
        end
      end
    end
  end
end
