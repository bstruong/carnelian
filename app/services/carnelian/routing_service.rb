# frozen_string_literal: true

module Carnelian
  # Applies Gmail taxonomy label mutations only — never removes INBOX/UNREAD.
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

    # Label-only: never removes or restores INBOX/UNREAD.
    # L8: when previously_applied is given, remove only prior ∩ managed (never protected).
    def apply!(email_message, labels:, previously_applied: nil)
      taxonomy_labels = Array(labels).compact.map(&:to_s).uniq
      gmail_add = taxonomy_labels.reject { |n| Carnelian::GmailLabels.protected_name?(n) }
      managed_labels = (Carnelian::GmailLabels.managed + LABEL_FOR.values + SECONDARY_TAGS).compact.uniq
      removable =
        if previously_applied.nil?
          managed_labels
        else
          Array(previously_applied).map(&:to_s) & managed_labels
        end
      remove_labels = (removable - gmail_add).reject { |n| Carnelian::GmailLabels.protected_name?(n) }

      account.client.apply_labels(
        remote_id: email_message.remote_id,
        add_labels: gmail_add,
        remove_labels: remove_labels
      )

      current = email_message.remote_labels_data
      email_message.update!(
        remote_labels_data: (current + gmail_add - remove_labels).uniq
      )

      { add_labels: gmail_add, remove_labels: remove_labels }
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

    def deferred_label?(label)
      LABEL_FOR.fetch_values("hold", "briefing", "suspect", "mute").include?(label.to_s)
    end

    def deferred_labels
      LABEL_FOR.fetch_values("hold", "briefing", "suspect", "mute")
    end
  end
end
