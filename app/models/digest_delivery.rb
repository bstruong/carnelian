# frozen_string_literal: true

class DigestDelivery < ApplicationRecord
  STATUSES = %w[ready reviewed].freeze
  PERIODS = %w[daily].freeze

  belongs_to :email_account

  validates :period, inclusion: { in: PERIODS }
  validates :status, inclusion: { in: STATUSES }
  validates :generated_at, presence: true

  scope :recent, -> { order(generated_at: :desc) }

  def item_ids_data
    return [] if item_ids.blank?

    JSON.parse(item_ids) rescue []
  end

  def item_ids_data=(arr)
    self.item_ids = Array(arr).map(&:to_i).to_json
    self.item_count = Array(arr).size
  end

  def messages
    EmailMessage.where(id: item_ids_data).includes(:triage_record, :email_account).order(received_at: :desc, id: :desc)
  end
end
