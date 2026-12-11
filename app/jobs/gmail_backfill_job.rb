# frozen_string_literal: true

require "google/apis/errors"
require "signet/oauth_2/client"

class GmailBackfillJob < ApplicationJob
  queue_as :default

  retry_on Net::OpenTimeout, Net::ReadTimeout, wait: :polynomially_longer, attempts: 3 do |job, error|
    job.record_failure(error)
  end

  retry_on Google::Apis::TransmissionError, Google::Apis::ServerError,
           wait: :polynomially_longer, attempts: 3 do |job, error|
    job.record_failure(error)
  end

  discard_on Signet::AuthorizationError, Google::Apis::AuthorizationError do |job, error|
    job.record_failure(error, auth: true)
  end

  def perform(gmail_backfill_id)
    @gmail_backfill_id = gmail_backfill_id
    backfill = GmailBackfill.find_by(id: gmail_backfill_id)
    return unless backfill
    return if backfill.status == GmailBackfill::STATUS_COMPLETED
    return if backfill.status == GmailBackfill::STATUS_FAILED

    account = backfill.email_account
    unless account&.active?
      backfill.mark_failed!("Email account is inactive")
      return
    end

    GmailBackfill.expire_stale!
    backfill.reload
    return if backfill.status == GmailBackfill::STATUS_FAILED

    result = Carnelian::GmailBackfillService.new(backfill).run_pages!
    if result == :continue
      self.class.perform_later(backfill.id)
      Rails.logger.info(
        "[GmailBackfillJob] continue backfill=#{backfill.id} #{backfill.reload.summary_line}"
      )
    else
      Carnelian::Notifications::NtfyService.clear_backfill_failure_alert!(backfill.reload)
      Carnelian::Monitoring::UptimeKumaHeartbeat.ping_sync!
      Rails.logger.info(
        "[GmailBackfillJob] complete backfill=#{backfill.id} #{backfill.summary_line}"
      )
    end
  rescue Signet::AuthorizationError, Google::Apis::AuthorizationError => e
    record_failure(e, auth: true)
  rescue Google::Apis::ClientError => e
    raise unless invalid_grant?(e)

    record_failure(e, auth: true)
  rescue Net::OpenTimeout, Net::ReadTimeout, Google::Apis::TransmissionError, Google::Apis::ServerError
    raise
  rescue StandardError => e
    record_failure(e)
    raise
  end

  def record_failure(error, auth: false)
    backfill = GmailBackfill.find_by(id: @gmail_backfill_id) ||
      GmailBackfill.find_by(id: Array(arguments).first)
    return unless backfill

    message = if auth || invalid_grant?(error)
      "Gmail authorization failed (#{error_message(error)}). Reconnect the account."
    else
      error_message(error)
    end

    backfill.mark_failed!(message)
    Carnelian::Notifications::NtfyService.notify_backfill_failure!(backfill)
    Rails.logger.warn(
      "[GmailBackfillJob] failed backfill=#{backfill.id}: #{error.class}: #{message}"
    )
  end

  def invalid_grant?(error)
    text = error_message(error)
    return true if text.include?("invalid_grant")
    return true if error.is_a?(Signet::AuthorizationError)
    return true if defined?(Google::Apis::AuthorizationError) && error.is_a?(Google::Apis::AuthorizationError)

    false
  end

  private

  def error_message(error)
    error.respond_to?(:message) ? error.message.to_s : error.to_s
  end
end
