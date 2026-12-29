# frozen_string_literal: true

module Carnelian
  # One global review gate: ENV overrides the account auto_label_threshold.
  module ConfidenceThreshold
    DEFAULT = 0.85

    module_function

    def value(account = nil)
      raw = ENV["CARNELIAN_CONFIDENCE_THRESHOLD"].presence ||
        account&.settings_data&.[]("auto_label_threshold") ||
        DEFAULT
      raw.to_f.clamp(0.0, 1.0)
    end

    def band(confidence, account = nil)
      confidence.to_f >= value(account) ? TriageRecord::BAND_HIGH : TriageRecord::BAND_REVIEW
    end
  end
end
