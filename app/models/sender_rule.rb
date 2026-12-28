# frozen_string_literal: true

class SenderRule < ApplicationRecord
  MATCH_TYPES = %w[email domain].freeze
  DESTINATIONS = Carnelian::RoutingService::DESTINATIONS
  SOURCES = %w[manual correction].freeze
  TARGET_LABELS = (Carnelian::GmailLabels::CATEGORIES - %w[Recruiters]).freeze

  belongs_to :email_account

  validates :pattern, presence: true
  validates :match_type, inclusion: { in: MATCH_TYPES }
  validates :destination, inclusion: { in: DESTINATIONS }
  validates :source, inclusion: { in: SOURCES }
  validates :pattern, uniqueness: { scope: :email_account_id }
  validates :target_label, inclusion: { in: TARGET_LABELS }, allow_blank: true

  before_validation :normalize_pattern
  before_validation :normalize_destination
  before_validation :normalize_target_label

  scope :recent, -> { order(updated_at: :desc) }

  def self.match_for(account, sender)
    address = extract_address(sender)
    return nil if address.blank?

    domain = address.split("@", 2).last&.downcase
    rules = account.sender_rules.to_a

    rules.find { |r| r.match_type == "email" && r.pattern == address } ||
      rules.find { |r| r.match_type == "domain" && domain.present? && r.pattern == "@#{domain}" }
  end

  def self.upsert_for!(account, sender:, destination:, source: "manual", target_label: nil)
    address = extract_address(sender)
    raise ArgumentError, "sender address required" if address.blank?

    rule = account.sender_rules.find_or_initialize_by(pattern: address)
    rule.match_type = "email"
    rule.destination = destination.to_s
    rule.source = source.to_s
    rule.target_label = target_label if target_label
    rule.save!
    rule
  end

  def self.extract_address(sender)
    return "" if sender.blank?

    (sender[/<([^>]+)>/, 1] || sender).to_s.strip.downcase
  end

  def display_pattern
    pattern
  end

  private

  def normalize_pattern
    self.pattern = pattern.to_s.strip.downcase
    self.match_type = "domain" if pattern.start_with?("@")
    self.pattern = "@#{pattern.delete_prefix('@')}" if match_type == "domain"
  end

  def normalize_destination
    self.destination = Carnelian::RoutingService::LEGACY_DESTINATION_MAP.fetch(destination.to_s, destination.to_s)
  end

  def normalize_target_label
    self.target_label = target_label.to_s.strip.presence
  end
end
