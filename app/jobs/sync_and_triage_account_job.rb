# frozen_string_literal: true

require "google/apis/errors"
require "signet/oauth_2/client"

class SyncAndTriageAccountJob < ApplicationJob
  queue_as :default

  # Transient Gmail / network failures — retry a few times, then surface on the account.
  retry_on Net::OpenTimeout, Net::ReadTimeout, wait: :polynomially_longer, attempts: 3 do |job, error|
    job.record_failure(error)
  end

  retry_on Google::Apis::TransmissionError, Google::Apis::ServerError,
           wait: :polynomially_longer, attempts: 3 do |job, error|
    job.record_failure(error)
  end

  # OAuth death cannot heal by retrying — stop immediately and show reauth hint.
  discard_on Signet::AuthorizationError, Google::Apis::AuthorizationError do |job, error|
    job.record_failure(error, auth: true)
  end

  def perform(email_account_id, limit: 25)
    @email_account_id = email_account_id
    account = EmailAccount.find_by(id: email_account_id)
    return unless account&.active?

    account.mark_sync_started!

    messages = account.sync!(limit: limit)
    stale_messages = Carnelian::TriageService.stale_for(account).to_a
    candidates = (messages + stale_messages).uniq
    triaged = 0
    candidates.each do |msg|
      stale = msg.triage_record&.classification_version != Carnelian::TriageService::CLASSIFICATION_VERSION
      next unless !msg.triaged? || stale

      Carnelian::TriageService.new(msg).triage!
      triaged += 1
    end

    account.mark_sync_succeeded!
    Carnelian::Notifications::NtfyService.clear_sync_failure_alert!(account)
    Carnelian::Monitoring::UptimeKumaHeartbeat.ping_sync!
    Rails.logger.info(
      "[SyncAndTriageAccountJob] account=#{account.id} new_messages=#{messages.size} " \
      "stale=#{stale_messages.size} triaged=#{triaged}"
    )
  rescue Signet::AuthorizationError, Google::Apis::AuthorizationError => e
    record_failure(e, auth: true)
  rescue Google::Apis::ClientError => e
    raise unless invalid_grant?(e)

    record_failure(e, auth: true)
  rescue Net::OpenTimeout, Net::ReadTimeout, Google::Apis::TransmissionError, Google::Apis::ServerError
    raise # retry_on handles these; record_failure runs after attempts exhausted
  rescue StandardError => e
    record_failure(e)
    raise
  end

  def record_failure(error, auth: false)
    account = EmailAccount.find_by(id: @email_account_id) ||
      EmailAccount.find_by(id: Array(arguments).first)
    return unless account

    message = if auth || invalid_grant?(error)
      "Gmail authorization failed (#{error_message(error)}). Reconnect the account."
    else
      error_message(error)
    end

    account.mark_sync_failed!(message)
    Carnelian::Notifications::NtfyService.notify_sync_failure!(account)
    Rails.logger.warn("[SyncAndTriageAccountJob] sync failed account=#{account.id}: #{error.class}: #{message}")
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
