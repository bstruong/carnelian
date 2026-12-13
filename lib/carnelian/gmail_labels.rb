# frozen_string_literal: true

module Carnelian
  # Canonical flat Gmail labels for label-only routing (exact name match).
  module GmailLabels
    CATEGORIES = %w[
      Interviews
      Recruiters
      Applications
      Digests
      Events
      Security
    ].freeze

    # Never create, rename, or strip these (Brian's filter-owned trees).
    PROTECTED_PREFIXES = %w[Employers Keep].freeze

    # Remaining legacy Carnelian labels (hidden); relabel/delete in later slices.
    LEGACY = %w[Focus Ops Briefing Ignore Hold People Shipping Receipts].freeze

    module_function

    def managed
      CATEGORIES
    end

    def protected_name?(name)
      n = name.to_s
      PROTECTED_PREFIXES.any? { |prefix| n == prefix || n.start_with?("#{prefix}/") }
    end
  end
end
