# frozen_string_literal: true

# Read-only inventory of a connected inbox's Gmail user labels.
# Identity is the immutable Gmail label_id; name is the current display name.
class GmailLabel < ApplicationRecord
  belongs_to :email_account

  validates :gmail_label_id, presence: true, uniqueness: { scope: :email_account_id }
  validates :name, presence: true
end
