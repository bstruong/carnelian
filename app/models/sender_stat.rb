# frozen_string_literal: true

class SenderStat < ApplicationRecord
  belongs_to :email_account

  validates :address, presence: true, uniqueness: { scope: :email_account_id }

  def self.record_sighting!(account, sender, focus: false)
    address = SenderRule.extract_address(sender)
    return if address.blank?

    stat = account.sender_stats.find_or_initialize_by(address: address)
    stat.seen_count = stat.seen_count.to_i + 1
    stat.focus_count = stat.focus_count.to_i + 1 if focus
    stat.last_seen_at = Time.current
    stat.save!
    stat
  end
end
