# frozen_string_literal: true

module Carnelian
  module InternalCategories
    ALL = %w[interviews applications digests events security].freeze

    ALIASES = {
      "interviews" => "interviews",
      "Interviews" => "interviews",
      "applications" => "applications",
      "Applications" => "applications",
      "application" => "applications",
      "digests" => "digests",
      "Digests" => "digests",
      "newsletter" => "digests",
      "events" => "events",
      "Events" => "events",
      "security" => "security",
      "Security" => "security",
      "phishing_threat" => "security"
    }.freeze

    module_function

    def normalize(value)
      ALIASES[value.to_s]
    end

    def valid?(value)
      ALL.include?(value.to_s)
    end
  end
end
