# frozen_string_literal: true

module Carnelian
  # Daily-work lists for the unified inbox session. Personal accounts contribute
  # current Gmail INBOX mail. Every other account keeps the existing Home
  # actionable set and Process queue. Routing destinations stay unchanged.
  class InboxSession
    HOME_LIMIT = 12
    PROCESS_LIMIT = 50

    def initialize(accounts:, current_account: nil)
      @accounts = Array(accounts)
      @current_account = current_account
    end

    def home_records
      load_records(:home, HOME_LIMIT)
    end

    def process_records
      load_records(:process, PROCESS_LIMIT)
    end

    def process_count
      selected_accounts.sum { |account| relation_for(account, :process).unscope(:order).count }
    end

    private

    def selected_accounts
      @current_account ? [ @current_account ] : @accounts
    end

    def relation_for(account, kind)
      records = account.triage_records
      return records.gmail_inbox if account.personal_inbox?

      kind == :home ? records.actionable : records.processing_queue
    end

    def load_records(kind, limit)
      rows = selected_accounts.flat_map do |account|
        relation_for(account, kind).includes(:email_message, :email_account).limit(limit).to_a
      end
      rows.sort_by { |record|
        message = record.email_message
        [ -(message.received_at || record.created_at).to_f, -message.id ]
      }.first(limit)
    end
  end
end
