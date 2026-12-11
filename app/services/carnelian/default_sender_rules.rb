# frozen_string_literal: true

module Carnelian
  # Code-defined sender-rule catalog (not live DB edits). Apply via
  # `bin/rails carnelian:sender_rules:seed EMAIL=...` after Brian approves.
  module DefaultSenderRules
    # Synthetic + well-known scheduling domains only — no personal addresses.
    CATALOG = [
      { pattern: "@calendly.com", match_type: "domain", destination: "focus" },
      { pattern: "@cal.com", match_type: "domain", destination: "focus" },
      { pattern: "@talentco.example", match_type: "domain", destination: "focus" },
      { pattern: "@hire.example", match_type: "domain", destination: "focus" },
      { pattern: "@acme.example", match_type: "domain", destination: "focus" },
      { pattern: "@startup.example", match_type: "domain", destination: "focus" },
      { pattern: "@chrono.example", match_type: "domain", destination: "focus" }
    ].freeze

    def self.apply!(account)
      CATALOG.each do |entry|
        rule = account.sender_rules.find_or_initialize_by(pattern: entry[:pattern])
        rule.match_type = entry[:match_type]
        rule.destination = entry[:destination]
        rule.source = "manual"
        rule.save!
      end
      CATALOG.size
    end
  end
end
