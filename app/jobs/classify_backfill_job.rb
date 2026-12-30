# frozen_string_literal: true

class ClassifyBackfillJob < ApplicationJob
  queue_as :default

  retry_on StandardError, wait: :polynomially_longer, attempts: 3

  # One in-flight drain so the 60s recurring tick, post-sync enqueue, and
  # remainder follow-up cannot classify the same pending row twice.
  limits_concurrency to: 1, key: "ClassifyBackfillJob", duration: 10.minutes

  # Two accounts × BatchSyncAndTriageJob default limit 25.
  DEFAULT_LIMIT = 50

  def perform(limit: DEFAULT_LIMIT)
    return 0 unless Carnelian::Eval::Classifier.model_available?

    count = 0
    TriageRecord.classify_pending.includes(:email_message).limit(limit).each do |record|
      Carnelian::TriageService.new(record.email_message).triage!
      count += 1
    end
    count
  end

  after_perform do
    next unless Carnelian::Eval::Classifier.model_available?
    next unless TriageRecord.classify_pending.exists?

    ClassifyBackfillJob.perform_later
  end
end
