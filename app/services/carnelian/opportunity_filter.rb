# frozen_string_literal: true

module Carnelian
  # Default Opportunities queue: inbound human outreach only.
  # Hard-hides noreply / automation so this tab never becomes a label-everything inbox.
  class OpportunityFilter
    AUTOMATION_KINDS = %w[automation noreply digest transactional newsletter].freeze

    def self.visible(candidates)
      Array(candidates).select { |candidate| visible?(candidate) }
    end

    def self.hidden(candidates)
      Array(candidates).reject { |candidate| visible?(candidate) }
    end

    def self.visible?(candidate)
      !automation?(candidate)
    end

    def self.automation?(candidate)
      kind = candidate_kind(candidate)
      return true if AUTOMATION_KINDS.include?(kind)

      DeterministicRanker.noreply_like_address?(candidate_email(candidate))
    end

    def self.candidate_email(candidate)
      if candidate.respond_to?(:from_email)
        candidate.from_email
      elsif candidate.respond_to?(:sender)
        SenderRule.extract_address(candidate.sender)
      else
        ""
      end
    end
    private_class_method :candidate_email

    def self.candidate_kind(candidate)
      value = candidate.respond_to?(:kind) ? candidate.kind : nil
      value.to_s.downcase
    end
    private_class_method :candidate_kind
  end
end
