# frozen_string_literal: true

# Dry-run classifier prediction for one sampled message. Never writes Gmail.
class AccuracySample < ApplicationRecord
  belongs_to :email_account
  belongs_to :email_message

  validates :email_message_id, uniqueness: true
  validates :stratum, presence: true
  validates :sampled_at, presence: true

  scope :pending_review, -> { where.not(email_message_id: Correction.select(:email_message_id)) }
  scope :reviewed, -> { where(email_message_id: Correction.select(:email_message_id)) }

  def predicted_labels_data
    return [] if predicted_labels.blank?

    parsed = JSON.parse(predicted_labels)
    parsed.is_a?(Array) ? parsed.map(&:to_s) : []
  rescue JSON::ParserError
    []
  end

  def predicted_labels_data=(labels)
    self.predicted_labels = Array(labels).map(&:to_s).to_json
  end
end
