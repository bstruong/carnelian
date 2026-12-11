# frozen_string_literal: true

class BatchSyncAndTriageJob < ApplicationJob
  queue_as :default

  # Fan out one job per active account so a single OpenTimeout cannot block siblings.
  def perform(limit: 25)
    accounts = EmailAccount.active.to_a
    if accounts.empty?
      Rails.logger.warn(
        "[BatchSyncAndTriageJob] No active EmailAccount rows — sync_status will report " \
        "no accounts configured. Connect via bin/rails email:connect_account."
      )
      return
    end

    accounts.each do |account|
      account.mark_sync_queued! unless account.sync_in_progress?
      SyncAndTriageAccountJob.perform_later(account.id, limit: limit)
    end
  end
end
