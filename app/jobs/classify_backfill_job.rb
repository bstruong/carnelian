# frozen_string_literal: true

class ClassifyBackfillJob < ApplicationJob
  queue_as :default

  retry_on StandardError, wait: :polynomially_longer, attempts: 3

  def perform(limit: 25)
    return 0 unless Carnelian::Eval::Classifier.model_available?

    count = 0
    TriageRecord.classify_pending.includes(:email_message).limit(limit).each do |record|
      Carnelian::TriageService.new(record.email_message).triage!
      count += 1
    end
    count
  end
end
