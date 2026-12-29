# frozen_string_literal: true

class EmailMessage < ApplicationRecord
  belongs_to :email_account
  has_one :triage_record, dependent: :destroy

  validates :remote_id, presence: true, uniqueness: { scope: :email_account_id }

  scope :recent, -> { order(received_at: :desc, id: :desc) }
  scope :unprocessed, -> { left_outer_joins(:triage_record).where(triage_records: { id: nil }) }
  # Current Gmail INBOX: exact system label id stored by sync in remote_labels JSON.
  scope :in_gmail_inbox, -> {
    where(
      "EXISTS (SELECT 1 FROM json_each(COALESCE(email_messages.remote_labels, '[]')) WHERE json_each.value = ?)",
      "INBOX"
    )
  }

  def triaged?
    triage_record.present?
  end

  def raw_headers_data
    return {} if raw_headers.blank?

    JSON.parse(raw_headers) rescue {}
  end

  def raw_headers_data=(hash)
    self.raw_headers = hash.to_json
  end

  def remote_labels_data
    return [] if remote_labels.blank?

    JSON.parse(remote_labels) rescue []
  end

  def remote_labels_data=(array)
    self.remote_labels = Array(array).to_json
  end
end
