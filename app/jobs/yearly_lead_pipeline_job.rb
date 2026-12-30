# frozen_string_literal: true

# Processes one calendar year of founder + recruiter lead exports against
# Watchtower, then enqueues the next year until end_year is complete.
class YearlyLeadPipelineJob < ApplicationJob
  queue_as :default
  # Ahead of EnrichTriageJob backlog so year slices are not starved.
  queue_with_priority 100
  retry_on Net::OpenTimeout, Net::ReadTimeout, wait: :polynomially_longer, attempts: 3

  def perform(year, end_year: Date.current.year, model: Carnelian::DEFAULT_MODEL_PRESET, limit: Carnelian::YearlyLeadPipeline::DEFAULT_LIMIT, artifact_dir: nil)
    year = year.to_i
    end_year = end_year.to_i

    Carnelian::YearlyLeadPipeline.new(
      year: year,
      model: model,
      limit: limit,
      artifact_dir: artifact_dir
    ).run!

    if year < end_year
      Rails.logger.info("[YearlyLeadPipelineJob] enqueueing year=#{year + 1} through #{end_year}")
      self.class.perform_later(year + 1, end_year: end_year, model: model, limit: limit, artifact_dir: artifact_dir)
    else
      Rails.logger.info("[YearlyLeadPipelineJob] complete through #{end_year}")
    end
  end
end
