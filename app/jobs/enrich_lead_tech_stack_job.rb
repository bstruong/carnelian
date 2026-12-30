# frozen_string_literal: true

# Backfills tech_stack onto accepted founder/recruiter lead artifacts by
# re-reading each source email (deterministic catalog + Watchtower).
class EnrichLeadTechStackJob < ApplicationJob
  queue_as :default
  queue_with_priority 50
  retry_on Net::OpenTimeout, Net::ReadTimeout, wait: :polynomially_longer, attempts: 3

  def perform(kind = "recruiter", model: Carnelian::DEFAULT_MODEL_PRESET, force: false, use_llm: true, next_kind: nil)
    Carnelian::LeadTechStackEnricher.new(
      kind: kind,
      model: model,
      force: force,
      use_llm: use_llm
    ).run!

    return if next_kind.blank?

    self.class.perform_later(next_kind, model: model, force: force, use_llm: use_llm)
  end
end
