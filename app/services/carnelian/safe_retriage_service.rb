# frozen_string_literal: true

module Carnelian
  # Reclassify existing triage rows. Dry-run stores predictions and never writes Gmail.
  class SafeRetriageService
    DEFAULT_LIMIT = 25
    Summary = Struct.new(:scanned, :predicted, :skipped, :errors, :applied, :review, keyword_init: true)

    def initialize(account, limit: DEFAULT_LIMIT, start_on: nil, end_on: nil, inbox_only: true)
      @account, @limit, @start_on, @end_on, @inbox_only = account, [ limit.to_i, 1 ].max, start_on, end_on, inbox_only
    end

    def dry_run!
      raise "local classifier unavailable" unless Eval::Classifier.model_available?

      summary = Summary.new(scanned: 0, predicted: 0, skipped: skipped_count, errors: 0, applied: 0, review: 0)
      candidate_messages.each do |message|
        summary.scanned += 1
        process_one!(message, summary)
      end
      summary
    end

    private

    def process_one!(message, summary)
      prediction = predict_strict!(message)
      store_prediction!(message.triage_record, prediction)
      summary.predicted += 1
    rescue StandardError => e
      Rails.logger.warn("[Carnelian::SafeRetriageService] retryable #{e.class}")
      summary.errors += 1
    end

    def predict_strict!(message)
      result = Eval::Classifier.predict(message)
      raise "classifier fallback" unless result.model_id.to_s == Eval::Classifier::CLASSIFY_MODEL

      result
    end

    def store_prediction!(record, prediction)
      record.update!(classifier_labels_data: prediction.labels, confidence: prediction.confidence,
        model_id: prediction.model_id, classified_at: Time.current)
    end

    def candidate_messages
      scoped_messages.where.not(triage_records: { status: TriageRecord::STATUS_USER_CORRECTED })
        .includes(:triage_record).limit(@limit).to_a
    end

    def skipped_count
      scoped_messages.where(triage_records: { status: TriageRecord::STATUS_USER_CORRECTED }).count
    end

    def scoped_messages
      rel = @account.email_messages.joins(:triage_record)
      rel = rel.merge(EmailMessage.in_gmail_inbox) if @inbox_only
      rel = rel.where(email_messages: { received_at: @start_on.beginning_of_day.. }) if @start_on
      rel = rel.where(email_messages: { received_at: ..@end_on.end_of_day }) if @end_on
      rel.order("email_messages.received_at DESC", "email_messages.id DESC")
    end
  end
end
