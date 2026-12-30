# frozen_string_literal: true

module Carnelian
  module Eval
    # Per-account agreement and Phase 2 hand-off bar: 95% over 200 emails and 2 weeks.
    class AccuracyProgress
      TARGET_AGREEMENT = 0.95
      TARGET_EMAILS = 200
      TARGET_DAYS = 14

      def self.for_accounts(accounts)
        accounts.map { |account| new(account).to_h }
      end

      def initialize(account)
        @account = account
      end

      def to_h
        rows = reviewed_rows
        n = rows.size
        agreed = rows.count { |pred, gold| pred == gold }
        started = Correction.where(email_account_id: @account.id).minimum(:created_at)
        days = started ? ((Time.current - started) / 1.day).floor : 0
        agreement = n.positive? ? agreed.fdiv(n) : 0.0
        {
          account: @account.name,
          reviewed: n,
          agreement: agreement,
          days: days,
          ready: n >= TARGET_EMAILS && days >= TARGET_DAYS && agreement >= TARGET_AGREEMENT
        }
      end

      private

      def reviewed_rows
        AccuracySample.reviewed.where(email_account_id: @account.id).includes(:email_message).filter_map do |sample|
          correction = Correction.latest_for_message(sample.email_message_id).first
          next unless correction

          [ sample.predicted_labels_data.uniq.sort, correction.to_labels_data.uniq.sort ]
        end
      end
    end
  end
end
