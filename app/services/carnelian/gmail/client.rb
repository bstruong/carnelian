# frozen_string_literal: true

require "cgi"
require "google/apis/gmail_v1"
require "googleauth"

module Carnelian
  module Gmail
    class Client
      FORBIDDEN_REMOVE_LABELS = %w[INBOX UNREAD SPAM].freeze

      attr_reader :account, :missing_labels, :last_newly_applied_ids

      def initialize(account)
        @account = account
        @missing_labels = []
        @last_newly_applied_ids = []
        inner = Google::Apis::GmailV1::GmailService.new
        inner.authorization = authorize_credentials!
        @service = LabelWriteGuard::Service.new(inner, account)
      end

      def fetch_messages(limit: 25, query: "newer_than:30d", page_token: nil)
        messages, = fetch_messages_page(limit: limit, query: query, page_token: page_token)
        messages
      end

      # Returns [messages, next_page_token] so callers can page without re-pulling
      # the same first N results. Spaces get_user_message calls to reduce Gmail
      # units/min quota pressure during large backfills.
      def fetch_messages_page(limit: 25, query: "newer_than:30d", page_token: nil)
        result = @service.list_user_messages(
          "me", max_results: [ limit, 500 ].min, q: query, page_token: page_token
        )
        messages = Array(result.messages).first(limit).filter_map do |summary|
          msg = fetch_message(summary.id)
          sleep 0.35
          msg
        end
        [ messages, result.next_page_token ]
      end

      def fetch_history(start_history_id:, limit: 500)
        changed_ids = []
        deleted_ids = []
        token = nil
        latest_history_id = start_history_id

        loop do
          result = @service.list_user_histories(
            "me",
            start_history_id: start_history_id,
            history_types: %w[messageAdded labelAdded labelRemoved messageDeleted],
            max_results: [ limit, 500 ].min,
            page_token: token
          )
          Array(result.history).each do |entry|
            latest_history_id = [ latest_history_id.to_i, entry.id.to_i ].max.to_s
            changed_ids.concat(history_message_ids(entry, :messages_added))
            changed_ids.concat(history_message_ids(entry, :labels_added))
            changed_ids.concat(history_message_ids(entry, :labels_removed))
            deleted_ids.concat(history_message_ids(entry, :messages_deleted))
          end
          latest_history_id = result.history_id.to_s if result.history_id.present?
          token = result.next_page_token
          break if token.blank? || changed_ids.uniq.size >= limit
        end

        changed_ids -= deleted_ids
        {
          messages: changed_ids.uniq.first(limit).filter_map { |id| fetch_message(id) },
          deleted_ids: deleted_ids.uniq,
          history_id: latest_history_id
        }
      end

      def current_history_id
        @service.get_user_profile("me").history_id.to_s
      end

      def apply_labels(remote_id:, add_labels: [], remove_labels: [])
        LabelWriteGuard.refuse_modify!(account: account, method_name: "users.messages.modify", reason: "Carnelian refuses name-based Gmail label writes")
      end

      # Modify by immutable Gmail label ids. Removals require apply-time provenance ids.
      def apply_label_ids(remote_id:, add_ids: [], remove_ids: [], provenance_ids: [])
        add_ids = Array(add_ids).map(&:to_s).uniq
        remove_ids = Array(remove_ids).map(&:to_s).uniq
        provenance_ids = Array(provenance_ids).map(&:to_s).uniq
        @last_newly_applied_ids = []
        return [] if add_ids.empty? && remove_ids.empty?

        live = live_label_catalog
        unknown = (add_ids + remove_ids).reject { |id| live.key?(id) }
        LabelWriteGuard.refuse_modify!(account: account, method_name: "users.messages.modify", reason: "Carnelian refuses unknown Gmail label ids: #{unknown.join(', ')}") if unknown.any?

        forbidden = remove_ids.select { |id| LabelWriteGuard.system_label_id?(id) || FORBIDDEN_REMOVE_LABELS.include?(id) }
        LabelWriteGuard.refuse_modify!(account: account, method_name: "users.messages.modify", reason: "Carnelian must not remove Gmail system labels: #{forbidden.join(', ')}") if forbidden.any?

        protected = remove_ids.select { |id| account.protected_label_name?(live[id]) }
        LabelWriteGuard.refuse_modify!(account: account, method_name: "users.messages.modify", reason: "Carnelian must not remove protected labels: #{protected.join(', ')}") if protected.any?

        unowned = remove_ids - provenance_ids
        LabelWriteGuard.refuse_modify!(account: account, method_name: "users.messages.modify", reason: "Carnelian refuses label removal without apply-time provenance: #{unowned.join(', ')}") if unowned.any?

        before = current_label_ids(remote_id)
        LabelWriteGuard.log_call!(account: account, method_name: "users.messages.modify", remote_id: remote_id, add_ids: add_ids, remove_ids: remove_ids, reason: "routing", provenance: provenance_ids)
        req = Google::Apis::GmailV1::ModifyMessageRequest.new(add_label_ids: add_ids, remove_label_ids: remove_ids)
        confirmed = Array(@service.modify_message("me", remote_id, req).label_ids).map(&:to_s)
        @last_newly_applied_ids = add_ids.select { |id| !before.include?(id) && confirmed.include?(id) }
        confirmed
      end

      def batch_add_inbox(remote_ids)
        batch_add_label_ids(remote_ids, add_ids: [ "INBOX" ])
      end

      def batch_add_labels(remote_ids, add_labels:)
        LabelWriteGuard.refuse_modify!(account: account, method_name: "users.messages.batchModify", reason: "Carnelian refuses name-based Gmail label writes")
      end

      def batch_add_label_ids(remote_ids, add_ids:)
        ids = Array(remote_ids).map(&:to_s).uniq
        add_ids = Array(add_ids).map(&:to_s).uniq
        return true if ids.empty? || add_ids.empty?

        live = live_label_catalog
        unknown = add_ids.reject { |id| live.key?(id) }
        LabelWriteGuard.refuse_modify!(account: account, method_name: "users.messages.batchModify", reason: "Carnelian refuses unknown Gmail label ids: #{unknown.join(', ')}") if unknown.any?

        LabelWriteGuard.log_call!(account: account, method_name: "users.messages.batchModify", add_ids: add_ids, remove_ids: [], reason: "batch_add")
        req = Google::Apis::GmailV1::BatchModifyMessagesRequest.new(ids: ids, add_label_ids: add_ids, remove_label_ids: [])
        with_gmail_backoff { @service.batch_modify_messages("me", req) }
        true
      end

      def delete_label_by_name!(name)
        LabelWriteGuard.refuse!(account: account, method_name: "users.labels.delete")
      end

      def create_user_label(*)
        LabelWriteGuard.refuse!(account: account, method_name: "users.labels.create")
      end

      def update_user_label(*)
        LabelWriteGuard.refuse!(account: account, method_name: "users.labels.update")
      end

      def live_label_catalog
        res = @service.list_user_labels("me")
        Array(res.labels).each_with_object({}) do |lbl, map|
          id = lbl.id.to_s
          next if id.blank?

          map[id] = lbl.name.to_s
        end
      end

      def get_labels
        res = @service.list_user_labels("me")
        Array(res.labels).map(&:name)
      end

      # Read-only user-label inventory: immutable id + current display name.
      def list_labels
        res = @service.list_user_labels("me")
        Array(res.labels).filter_map do |lbl|
          next if lbl.type.to_s == "system"

          id = lbl.id.to_s
          name = lbl.name.to_s
          next if id.blank? || name.blank?

          { gmail_label_id: id, name: name }
        end
      end

      # Gmail message labelIds are opaque (Label_N). Map id → exact name for
      # catalog scans that store either form in remote_labels_data.
      def label_name_by_id
        res = @service.list_user_labels("me")
        Array(res.labels).each_with_object({}) do |lbl, map|
          id = lbl.id.to_s
          name = lbl.name.to_s
          next if id.blank? || name.blank?

          map[id] = name
        end
      end

      # Public full-message fetch for lead body hydration / audits.
      def fetch_full_message(remote_id)
        fetch_message(remote_id)
      end

      private

      def with_gmail_backoff(attempts: 5)
        delay = 1.0
        attempts.times do |i|
          begin
            return yield
          rescue Google::Apis::RateLimitError, Google::Apis::ServerError => e
            raise if i == attempts - 1
            Rails.logger.warn("[carnelian.gmail] backoff #{delay}s after #{e.class}")
            sleep delay
            delay *= 2
          end
        end
      end

      def fetch_message(id)
        parse_message(@service.get_user_message("me", id, format: "full"))
      rescue Google::Apis::ClientError => e
        raise unless e.status_code == 404
      end

      def current_label_ids(remote_id)
        Array(@service.get_user_message("me", remote_id, format: "minimal").label_ids).map(&:to_s)
      rescue Google::Apis::ClientError => e
        raise unless e.status_code == 404

        []
      end

      def history_message_ids(entry, field)
        Array(entry.public_send(field)).filter_map { |change| change.message&.id }
      end

      def authorize_credentials!
        client = Signet::OAuth2::Client.new(
          token_credential_uri: "https://oauth2.googleapis.com/token",
          client_id: account.client_id.presence || Rails.application.credentials.dig(:google, :client_id) || ENV["GOOGLE_CLIENT_ID"],
          client_secret: account.client_secret.presence || Rails.application.credentials.dig(:google, :client_secret) || ENV["GOOGLE_CLIENT_SECRET"],
          refresh_token: account.refresh_token,
          access_token: account.access_token,
          expires_at: account.token_expires_at
        )

        if client.expired? && client.refresh_token.present?
          client.refresh!
          account.update!(
            access_token: client.access_token,
            token_expires_at: client.expires_at
          )
        end

        client
      end

      def parse_message(msg)
        headers = {}
        (msg.payload&.headers || []).each do |hdr|
          headers[hdr.name] = hdr.value
        end

        body_plain, body_html = extract_bodies(msg.payload)

        {
          remote_id: msg.id,
          thread_id: msg.thread_id,
          sender: headers["From"] || "unknown",
          recipient: headers["To"] || account.email,
          subject: headers["Subject"] || "(No Subject)",
          snippet: CGI.unescapeHTML(msg.snippet.to_s),
          body_plain: body_plain,
          body_html: body_html,
          received_at: Time.at((msg.internal_date.to_i / 1000.0)),
          raw_headers: headers,
          remote_labels: msg.label_ids || []
        }
      end

      def extract_bodies(payload)
        return ["", ""] if payload.nil?

        plain = ""
        html = ""

        if payload.parts.present?
          payload.parts.each do |part|
            if part.mime_type == "text/plain" && part.body&.data
              plain += decode_base64(part.body.data)
            elsif part.mime_type == "text/html" && part.body&.data
              html += decode_base64(part.body.data)
            elsif part.parts.present?
              p_plain, p_html = extract_bodies(part)
              plain += p_plain
              html += p_html
            end
          end
        elsif payload.body&.data
          decoded = decode_base64(payload.body.data)
          if payload.mime_type == "text/html"
            html = decoded
          else
            plain = decoded
          end
        end

        [plain, html]
      end

      def decode_base64(data)
        return "" if data.nil?

        str = data.to_s
        # google-api-client often returns already-decoded bytes tagged ASCII-8BIT.
        decoded =
          begin
            Base64.urlsafe_decode64(str)
          rescue ArgumentError
            str
          end
        utf8 = decoded.to_s.force_encoding(Encoding::UTF_8)
        utf8 = utf8.encode(Encoding::UTF_8, invalid: :replace, undef: :replace) unless utf8.valid_encoding?
        utf8
      end
    end
  end
end
