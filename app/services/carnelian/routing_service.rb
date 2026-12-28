# frozen_string_literal: true

module Carnelian
  # Applies Gmail taxonomy label mutations only — never removes INBOX/UNREAD.
  # Destination keys stay focus/hold/briefing/suspect/mute for queue UX;
  # Gmail labels are the six flat names (mute/focus/hold → no primary label).
  class RoutingService
    DESTINATIONS = %w[focus hold briefing suspect mute].freeze

    LABEL_FOR = {
      "focus" => nil,
      "hold" => nil,
      "briefing" => "Digests",
      "suspect" => "Security",
      "mute" => nil
    }.freeze

    # Remap legacy suggested labels until the ranker emits six-flat names.
    LEGACY_LABEL_REMAP = {
      "Briefing" => "Digests",
      "Suspect" => "Security",
      "Ignore" => nil,
      "Focus" => nil,
      "Hold" => nil,
      "Ops" => nil,
      "Money" => nil,
      "People" => nil,
      "Receipts" => nil,
      "Shipping" => nil,
      "Subscriptions/Newsletters" => "Digests",
      "Security/Quarantine" => "Security",
      "Archive/Reference" => nil
    }.freeze

    SECONDARY_TAGS = [].freeze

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
    # Apply and record only labels that already exist on this account — never create.
    def apply!(email_message, labels:, previously_applied: nil)
      present = existing_label_names
      taxonomy_labels = remap_suggested_labels(labels)
      gmail_add = taxonomy_labels.reject { |n| Carnelian::GmailLabels.protected_name?(n) }
                                 .select { |n| present.include?(n) }
      managed_labels = managed_gmail_labels
      removable =
        if previously_applied.nil?
          managed_labels
        else
          Array(previously_applied).map(&:to_s) & managed_labels
        end
      remove_labels = (removable - gmail_add).reject { |n| Carnelian::GmailLabels.protected_name?(n) }
                                            .select { |n| present.include?(n) }

      account.client.apply_labels(
        remote_id: email_message.remote_id,
        add_labels: gmail_add,
        remove_labels: remove_labels
      )

      missing = Array(account.client.missing_labels).map(&:to_s)
      applied = gmail_add - missing
      removed = remove_labels - missing

      current = email_message.remote_labels_data
      email_message.update!(
        remote_labels_data: (current + applied - removed).uniq
      )

      { add_labels: applied, remove_labels: removed }
    end

    def existing_label_names
      @existing_label_names ||= Array(account.client.get_labels).map(&:to_s)
    end

    def managed_gmail_labels
      (
        Carnelian::GmailLabels.managed +
        Carnelian::GmailLabels::LEGACY +
        LABEL_FOR.values +
        SECONDARY_TAGS +
        %w[Suspect Money]
      ).compact.uniq
    end

    def labels_for_destination(destination, suggested: [])
      destination = normalize_destination(destination)
      base = remap_suggested_labels(suggested)
      tag = LABEL_FOR[destination]

      case destination
      when "mute"
        []
      when "suspect"
        [ tag ].compact
      when "briefing"
        (base + [ tag ].compact).uniq
      when "focus", "hold"
        (base + [ tag ].compact).uniq
      else
        base
      end
    end

    def destination_for(category:, urgency:, labels: [])
      labels = remap_suggested_labels(labels)
      category = category.to_s
      urgency = urgency.to_s.upcase

      return "suspect" if %w[security phishing_threat Security].include?(category) || labels.include?("Security")
      return "mute" if %w[promotion spam].include?(category)
      return "briefing" if %w[newsletter Digests].include?(category) || labels.include?("Digests")
      return "focus" if category == "Interviews" || labels.include?("Interviews")
      return "hold" if category == "Events" || labels.include?("Events")
      return "hold" if %w[receipt shipping application reference Applications].include?(category)
      return "hold" if urgency == "P4"

      "focus"
    end

    def deferred_label?(label)
      deferred_labels.include?(label.to_s)
    end

    def deferred_labels
      [ LABEL_FOR["briefing"], LABEL_FOR["suspect"] ].compact
    end

    private

    def remap_suggested_labels(labels)
      Array(labels).compact.map(&:to_s).filter_map { |name| LEGACY_LABEL_REMAP.key?(name) ? LEGACY_LABEL_REMAP[name] : name }.uniq
    end
  end
end
