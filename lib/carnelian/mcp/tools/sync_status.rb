# frozen_string_literal: true

module Carnelian
  module Mcp
    module Tools
      class SyncStatus < MCP::Tool
        tool_name "sync_status"
        description "Per-account Gmail sync health (no live Gmail call)."
        annotations(
          read_only_hint: true,
          destructive_hint: false,
          idempotent_hint: true,
          open_world_hint: false
        )
        input_schema(
          properties: {
            email: {
              type: "string",
              description: "Filter one mailbox; omit = all active accounts"
            }
          }
        )

        NO_ACCOUNTS_MESSAGE =
          "No Gmail accounts configured. Connect via `bin/rails email:connect_account` " \
          "on the Carnelian pod (see deploy/k8s/GMAIL_SYNC_RECOVERY.md)."

        class << self
          def call(email: nil, server_context: nil)
            scope = EmailAccount.active.order(:id)
            needle = email.to_s.strip.downcase
            filtered = needle.present?
            scope = scope.where("LOWER(email) = ?", needle) if filtered

            counts = EmailMessage.where(email_account_id: scope.select(:id)).group(:email_account_id).count
            accounts = scope.map { |account| account_row(account, counts[account.id].to_i) }

            payload = {
              "accounts" => accounts,
              "account_count" => accounts.size
            }

            if accounts.empty?
              payload["configured"] = false
              payload["message"] =
                if filtered
                  "No active account matching email=#{needle.inspect}."
                else
                  NO_ACCOUNTS_MESSAGE
                end
            else
              payload["configured"] = true
            end

            OpportunityPresenter.json_text(payload)
          end

          private

          def account_row(account, message_count)
            {
              "email" => account.email,
              "name" => account.name,
              "last_synced_at" => OpportunityPresenter.iso8601(account.last_synced_at),
              "last_sync_status" => account.last_sync_status,
              "last_sync_error" => account.last_sync_error.to_s.truncate(500).presence,
              "sync_in_progress" => account.sync_in_progress?,
              "sync_started_at" => OpportunityPresenter.iso8601(account.sync_started_at),
              "message_count" => message_count
            }
          end
        end
      end
    end
  end
end
