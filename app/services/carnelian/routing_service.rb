# frozen_string_literal: true

module Carnelian
  # Applies Gmail label mutations and decides when mail should leave INBOX.
  # Destinations use Carnelian-native Focus/Hold/Briefing/Suspect/Mute folders.
  class RoutingService
    DESTINATIONS = %w[focus hold briefing suspect mute].freeze

    LABEL_FOR = {
      "focus" => "Focus",
      "hold" => "Hold",
      "briefing" => "Briefing",
      "suspect" => "Suspect",
      "mute" => "Ignore"  # Gmail rejects reserved Mute/Muted
    }.freeze

    SECONDARY_TAGS = %w[Ops Money People Receipts Shipping Applications].freeze

    DEFERRED = %w[hold briefing suspect mute].freeze
    DIGEST_DESTINATIONS = %w[hold briefing].freeze

    # Legacy keys accepted during transition / older tests.
    LEGACY_DESTINATION_MAP = {
      "inbox" => "focus",
      "later" => "hold",
      "news" => "briefing",
      "quarantine" => "suspect",
      "blackhole" => "mute"
    }.freeze

    attr_reader :account

    def initialize(account)
      @account = account
    end

    def normalize_destination(destination)
      key = destination.to_s
      LEGACY_DESTINATION_MAP.fetch(key, key)
    end

    def apply!(email_message, labels:, leave_inbox: false, restore_inbox: false)
      taxonomy_labels = Array(labels).compact.map(&:to_s).uniq
      gmail_add = taxonomy_labels.dup
      managed_labels = LABEL_FOR.values + SECONDARY_TAGS
      remove_labels = managed_labels - taxonomy_labels

      if leave_inbox
        remove_labels << "INBOX"
      elsif restore_inbox
        gmail_add = (gmail_add + [ "INBOX" ]).uniq
      end

      account.client.apply_labels(
        remote_id: email_message.remote_id,
        add_labels: gmail_add,
        remove_labels: remove_labels
      )

      current = email_message.remote_labels_data
      email_message.update!(
        remote_labels_data: (current + gmail_add - remove_labels).uniq
      )

      # Callers persist taxonomy labels only; INBOX restore is a routing side effect.
      { add_labels: taxonomy_labels, remove_labels: remove_labels }
    end


    def labels_for_destination(destination, suggested: [])
      destination = normalize_destination(destination)
      base = Array(suggested).compact.map(&:to_s)
      tag = LABEL_FOR[destination]

      case destination
      when "focus"
        (base + [ tag ].compact).uniq
      when "hold", "briefing"
        (base + [ tag ]).uniq
      when "suspect", "mute"
        [ tag ]
      else
        base
      end
    end

    def destination_for(category:, urgency:, labels: [])
      labels = Array(labels).map(&:to_s)
      category = category.to_s
      urgency = urgency.to_s.upcase

      return "suspect" if %w[security phishing_threat].include?(category) || labels.include?(LABEL_FOR["suspect"]) || labels.include?("Security/Quarantine")
      return "mute" if %w[promotion spam].include?(category) || labels.include?(LABEL_FOR["mute"])
      return "briefing" if category == "newsletter" || labels.include?(LABEL_FOR["briefing"]) || labels.include?("Subscriptions/Newsletters")
      return "hold" if %w[receipt shipping application reference].include?(category)
      return "hold" if urgency == "P4" || labels.include?(LABEL_FOR["hold"]) || labels.include?("Archive/Reference")

      "focus"
    end

    def leave_inbox_for?(category:, urgency:, destination: nil)
      settings = account.settings_data
      category = category.to_s
      urgency = urgency.to_s.upcase
      destination = normalize_destination(destination || destination_for(category: category, urgency: urgency))

      return false if destination == "focus"
      return true if destination == "mute"
      return true if destination == "suspect" && truthy?(settings["auto_quarantine_phishing"])
      return true if %w[hold briefing].include?(destination) && truthy?(settings["auto_archive_p4"])
      return true if urgency == "P4" && truthy?(settings["auto_archive_p4"]) && category != "phishing_threat"

      false
    end


    def deferred_label?(label)
      LABEL_FOR.fetch_values("hold", "briefing", "suspect", "mute").include?(label.to_s)
    end

    def deferred_labels
      LABEL_FOR.fetch_values("hold", "briefing", "suspect", "mute")
    end

    private

    def truthy?(value)
      value == true || value.to_s == "true" || value.to_s == "1"
    end
  end
end
