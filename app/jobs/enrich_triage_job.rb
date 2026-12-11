# frozen_string_literal: true

class EnrichTriageJob < ApplicationJob
  queue_as :default

  def perform(triage_record_id)
    record = TriageRecord.find_by(id: triage_record_id)
    return if record.nil?

    Carnelian::EnrichmentService.new(record).enrich!
  end
end
