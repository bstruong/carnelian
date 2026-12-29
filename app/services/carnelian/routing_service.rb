# frozen_string_literal: true

module Carnelian
  # Applies and removes only existing mapped label ids. Never creates labels.
  # Destination keys stay focus/hold/briefing/suspect/mute for queue UX.
  # Removals require apply-time provenance; never INBOX/UNREAD/SPAM/CATEGORY_* or Keep/*.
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

    # Resolve Gmail writes by mapped label_id. NULL mappings skip labeling.
    # Removals use apply-time provenance ids only — never names or remote_labels.
    def apply!(email_message, labels:, previously_applied: nil)
      account.seed_null_category_mappings!
      add_ids = mapped_label_ids(labels)
      managed_ids = mapped_label_ids(Carnelian::InternalCategories::ALL)
      prior_ids = provenance_ids(previously_applied)
      removable = prior_ids & managed_ids
      remove_ids = (removable - add_ids).reject { |id| protected_label_id?(id) || Carnelian::Gmail::LabelWriteGuard.system_label_id?(id) }
      add_ids = add_ids.reject { |id| protected_label_id?(id) }

      confirmed = []
      newly = []
      unless add_ids.empty? && remove_ids.empty?
        confirmed = Array(account.client.apply_label_ids(
          remote_id: email_message.remote_id,
          add_ids: add_ids,
          remove_ids: remove_ids,
          provenance_ids: prior_ids
        )).map(&:to_s)
        newly = Array(account.client.last_newly_applied_ids).map(&:to_s)
      end

      removed = remove_ids.reject { |id| confirmed.include?(id) }
      kept = prior_ids - removed
      provenance = (kept + newly).uniq

      if newly.any? || removed.any?
        current = email_message.remote_labels_data
        email_message.update!(remote_labels_data: (current + newly - removed).uniq)
      end

      { add_labels: provenance, remove_labels: removed }
    end

    def mapped_label_ids(labels)
      Array(labels).filter_map { |label|
        category = Carnelian::InternalCategories.normalize(label)
        id = category && account.category_label_mappings.find_by(internal_category: category)&.gmail_label_id
        id if id.present? && account.gmail_labels.exists?(gmail_label_id: id)
      }.uniq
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

    # Stored names are not provenance. Only inventory ids Carnelian recorded.
    def provenance_ids(values)
      Array(values).map(&:to_s).select { |value| account.gmail_labels.exists?(gmail_label_id: value) }
    end

    def protected_label_id?(label_id)
      name = account.gmail_labels.find_by(gmail_label_id: label_id)&.name
      account.protected_label_name?(name)
    end
  end
end
