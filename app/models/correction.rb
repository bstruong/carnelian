# frozen_string_literal: true

# User-confirmed label answer for one message. Deletable. Never stores bodies.
class Correction < ApplicationRecord
  SOURCES = %w[relabel review_confirm review_override].freeze

  belongs_to :email_account
  belongs_to :email_message

  validates :source, inclusion: { in: SOURCES }
  validate :labels_must_be_arrays

  scope :latest_for_message, ->(message_id) { where(email_message_id: message_id).order(created_at: :desc, id: :desc) }

  def from_labels_data
    parse_labels(from_labels)
  end

  def from_labels_data=(labels)
    self.from_labels = Array(labels).map(&:to_s).to_json
  end

  def to_labels_data
    parse_labels(to_labels)
  end

  def to_labels_data=(labels)
    self.to_labels = Array(labels).map(&:to_s).to_json
  end

  private

  def parse_labels(raw)
    return [] if raw.blank?

    parsed = JSON.parse(raw)
    parsed.is_a?(Array) ? parsed.map(&:to_s) : []
  rescue JSON::ParserError
    []
  end

  def labels_must_be_arrays
    errors.add(:from_labels, "must be a JSON array") unless from_labels_data.is_a?(Array)
    errors.add(:to_labels, "must be a JSON array") unless to_labels_data.is_a?(Array)
  end
end
