# frozen_string_literal: true

module Carnelian
  module Eval
    # Stratified recent-mail sample plus dry-run 12B classify. Never writes Gmail.
    class AccuracySampler
      DEFAULT_LIMIT = 100
      LOOKBACK = 500

      def self.call(account:, limit: DEFAULT_LIMIT)
        new(account, limit).call
      end

      def initialize(account, limit)
        @account = account
        @limit = Integer(limit).clamp(1, 500)
        @label_names = account.gmail_labels.pluck(:gmail_label_id, :name).to_h
      end

      def call
        picked = pick_stratified
        picked.map { |message, stratum| persist!(message, stratum) }
      end

      private

      def pick_stratified
        already = AccuracySample.where(email_account_id: @account.id).select(:email_message_id)
        recent = @account.email_messages.includes(:triage_record).where.not(id: already).limit(LOOKBACK)
        buckets = Hash.new { |h, k| h[k] = [] }
        recent.each { |message| buckets[stratum_for(message)] << message }
        keys = buckets.keys.sort
        picked = []
        until picked.size >= @limit || keys.all? { |key| buckets[key].empty? }
          keys.each do |key|
            break if picked.size >= @limit
            message = buckets[key].shift
            picked << [ message, key ] if message
          end
        end
        picked
      end

      def stratum_for(message)
        category = message.triage_record&.category.to_s.strip
        return category if category.present?

        names = message.remote_labels_data.filter_map { |id| @label_names[id.to_s] }.sort
        names.first.presence || "unlabeled"
      end

      def persist!(message, stratum)
        result = Classifier.predict(message)
        AccuracySample.create!(
          email_account: @account, email_message: message,
          predicted_labels_data: result.labels, confidence: result.confidence,
          model_id: result.model_id, stratum: stratum, sampled_at: Time.current
        )
      end
    end
  end
end
