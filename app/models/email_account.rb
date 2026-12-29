# frozen_string_literal: true

class EmailAccount < ApplicationRecord
  encrypts :access_token, :refresh_token, :client_secret

  has_many :email_messages, -> { order(received_at: :desc, id: :desc) }, dependent: :destroy
  has_many :triage_records, dependent: :destroy
  has_many :sender_rules, dependent: :destroy
  has_many :digest_deliveries, dependent: :destroy
  has_many :sender_stats, dependent: :destroy
  has_many :analyze_chats, dependent: :destroy
  has_many :gmail_backfills, dependent: :destroy
  has_many :gmail_labels, dependent: :destroy
  has_many :category_label_mappings, dependent: :destroy

  after_create :seed_null_category_mappings!

  validates :name, presence: true
  validates :email, presence: true, uniqueness: true

  scope :active, -> { where(active: true) }

  SYNC_STATUS_QUEUED = "queued"
  SYNC_STATUS_RUNNING = "running"
  SYNC_STATUS_OK = "ok"
  SYNC_STATUS_ERROR = "error"

  after_initialize do
    self.active = true if active.nil?
  end

  def mark_sync_queued!
    update!(last_sync_status: SYNC_STATUS_QUEUED, last_sync_error: nil, sync_started_at: Time.current)
  end

  def mark_sync_started!
    update!(last_sync_status: SYNC_STATUS_RUNNING, sync_started_at: Time.current)
  end

  def mark_sync_succeeded!
    update!(last_sync_status: SYNC_STATUS_OK, last_sync_error: nil)
  end

  def mark_sync_failed!(error)
    message =
      case error
      when String then error
      when Exception then error.message.to_s
      else error.to_s
      end
    update!(last_sync_status: SYNC_STATUS_ERROR, last_sync_error: message.truncate(2_000))
  end

  def sync_in_progress?
    last_sync_status.in?([ SYNC_STATUS_QUEUED, SYNC_STATUS_RUNNING ])
  end


  DEFAULT_SETTINGS = {
    "auto_label_threshold" => 0.85,
    "auto_quarantine_phishing" => false,
    "notify_on_p1" => true,
    "notify_on_uncertain" => true,
    "digest_enabled" => true,
    "digest_hour" => 7,
    "llm_enrichment_enabled" => true,
    "linkedin_dms_only" => false,
    "file_job_applications" => false,
    "model_preset" => "gemma4-4b",
    "deep_audit_model_preset" => "gemma4-27b"
  }.freeze

  # Job-search Developer inbox defaults when keys are absent from stored JSON.
  # Explicit live false/true always wins. Does not rewrite the database.
  DEVELOPER_INBOX_DEFAULTS = {
    "linkedin_dms_only" => true,
    "file_job_applications" => true
  }.freeze

  DEFAULT_TAXONOMY = {
    "labels" => [
      { "name" => "Focus", "description" => "Mail that should interrupt you" },
      { "name" => "Hold", "description" => "Deferred mail to read when ready" },
      { "name" => "Briefing", "description" => "Lists, newsletters, and product updates" },
      { "name" => "Suspect", "description" => "Spoof, phishing, or credential risk" },
      { "name" => "Ignore", "description" => "Trained ignore; excluded from digests" },
      { "name" => "Ops", "description" => "Homelab and infrastructure alerts" },
      { "name" => "Money", "description" => "Receipts, invoices, and billing" },
      { "name" => "Receipts", "description" => "Completed purchases and payment confirmations" },
      { "name" => "Shipping", "description" => "Delivery and package tracking updates" },
      { "name" => "Applications", "description" => "Job application status and ATS confirmations" },
      { "name" => "People", "description" => "Human threads that may need a reply" }
    ],
    "routing_rules" => [
      "Route ops alerts to Focus with Ops tag",
      "Route list mail to Briefing",
      "Archive completed receipts under Receipts and routine delivery updates under Shipping",
      "File ATS application-status no-replies under Applications",
      "Hide promotions and spam under Ignore",
      "Route unknown cold mail to Hold",
      "Route phishing heuristics to Suspect"
    ]
  }.freeze

  def developer_inbox?
    name.to_s.match?(/\bdeveloper\b/i)
  end

  def settings_data
    stored =
      if settings.blank?
        {}
      else
        JSON.parse(settings) rescue {}
      end
    base = DEFAULT_SETTINGS.merge(stored)
    if developer_inbox?
      DEVELOPER_INBOX_DEFAULTS.each do |key, value|
        base[key] = value unless stored.key?(key)
      end
    end
    base
  rescue
    DEFAULT_SETTINGS.dup
  end

  def settings_data=(hash)
    self.settings = hash.to_json
  end

  def taxonomy_data
    return DEFAULT_TAXONOMY.dup if taxonomy.blank?

    JSON.parse(taxonomy) rescue DEFAULT_TAXONOMY.dup
  end

  def taxonomy_data=(hash)
    self.taxonomy = hash.to_json
  end

  def allowed_labels
    Array(taxonomy_data["labels"]).map { |l| l["name"] }
  end

  def client
    Carnelian::Gmail::Factory.for(self)
  end

  def sync!(limit: 25, query: nil, full: false)
    Carnelian::SyncService.new(self).sync!(limit: limit, query: query, full: full)
  end

  def seed_null_category_mappings!
    Carnelian::InternalCategories::ALL.each do |category|
      category_label_mappings.find_or_create_by!(internal_category: category)
    end
  end

  def map_category_label!(category, gmail_label_id)
    seed_null_category_mappings!
    key = Carnelian::InternalCategories.normalize(category)
    raise ArgumentError, "unknown internal category" if key.blank?

    mapping = category_label_mappings.find_by!(internal_category: key)
    mapping.update!(gmail_label_id: gmail_label_id.presence)
    mapping
  end

  def suggested_category_labels
    gmail_labels.each_with_object({}) do |label, memo|
      key = Carnelian::InternalCategories.normalize(label.name)
      memo[key] ||= label.gmail_label_id if key
    end
  end

  def protected_label_prefixes
    Array(settings_data["protected_label_prefixes"].presence || Carnelian::GmailLabels::PROTECTED_PREFIXES)
  end

  def protected_label_name?(name)
    n = name.to_s
    protected_label_prefixes.any? { |prefix| n == prefix || n.start_with?("#{prefix}/") }
  end

  def mapped_gmail_label_ids
    category_label_mappings.where.not(gmail_label_id: [ nil, "" ]).pluck(:gmail_label_id).map(&:to_s)
  end

  # v10 re-triage waits until at least one category is mapped, unless the
  # operator explicitly opts in to unlabeled re-triage.
  def classification_retriage_ready?
    return true if category_label_mappings.where.not(gmail_label_id: [ nil, "" ]).exists?

    value = settings_data["allow_unmapped_classification_retriage"]
    value == true || value.to_s == "true" || value.to_s == "1"
  end
end
