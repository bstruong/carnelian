# frozen_string_literal: true

module Carnelian
  class SyncService
    attr_reader :account

    def initialize(account)
      @account = account
    end

    # Incremental by default. Pass full: true to ignore the history cursor and
    # pull a bounded Gmail search (training backfill / first load).
    def sync!(limit: 25, query: nil, full: false)
      Carnelian::LabelInventorySync.new(account).sync!
      client = account.client
      history = full ? nil : incremental_history(client, limit)
      search_query = query.presence || "newer_than:90d"
      raw_messages = history ? history[:messages] : client.fetch_messages(limit: limit, query: search_query)
      deleted_ids = history ? history[:deleted_ids] : []
      saved_messages = []

      EmailMessage.transaction do
        account.email_messages.where(remote_id: deleted_ids).destroy_all if deleted_ids.any?

        raw_messages.each do |raw|
          msg = account.email_messages.find_or_initialize_by(remote_id: raw[:remote_id])
          msg.assign_attributes(
            thread_id: raw[:thread_id],
            sender: raw[:sender],
            recipient: raw[:recipient],
            subject: raw[:subject],
            snippet: raw[:snippet],
            body_plain: raw[:body_plain],
            body_html: raw[:body_html],
            received_at: raw[:received_at],
            raw_headers_data: raw[:raw_headers] || {},
            remote_labels_data: raw[:remote_labels] || []
          )
          msg.save!
          saved_messages << msg
        end

        cursor = history&.dig(:history_id)
        cursor ||= client.current_history_id if client.respond_to?(:current_history_id)
        account.update!(last_synced_at: Time.current, sync_cursor: cursor.presence || account.sync_cursor)
      end

      saved_messages
    end

    private

    def incremental_history(client, limit)
      return if account.sync_cursor.blank? || !client.respond_to?(:fetch_history)

      client.fetch_history(start_history_id: account.sync_cursor, limit: limit)
    rescue Google::Apis::ClientError => e
      # Gmail expires history cursors after roughly a week. A bounded full sync
      # re-establishes the cursor without interrupting scheduled syncs.
      raise unless [ 404, 400 ].include?(e.status_code)

      Rails.logger.info("[Carnelian::SyncService] Gmail history cursor expired; rebuilding")
      nil
    end
  end
end
