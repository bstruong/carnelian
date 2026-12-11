# frozen_string_literal: true

class AnalyzeChat < ApplicationRecord
  belongs_to :email_account
  has_many :analyze_messages, -> { order(:created_at, :id) }, dependent: :destroy, inverse_of: :analyze_chat

  validates :thread_id, presence: true, uniqueness: { scope: :email_account_id }
  validates :opportunity_key, presence: true

  # Stable chat scope for an Opportunity catalog row (account + Gmail thread).
  def self.for_opportunity!(opportunity)
    account_id = opportunity.email_account_id
    raise ArgumentError, "opportunity missing email_account_id" if account_id.blank?

    thread_id = opportunity.provider_thread_id.to_s.presence || opportunity.id.to_s
    key = opportunity.id.to_s

    chat = find_or_initialize_by(email_account_id: account_id, thread_id: thread_id)
    chat.opportunity_key = key
    chat.save! if chat.new_record? || chat.opportunity_key_changed?
    chat
  end

  def self.find_for_opportunity(opportunity)
    account_id = opportunity.email_account_id
    return nil if account_id.blank?

    thread_id = opportunity.provider_thread_id.to_s.presence || opportunity.id.to_s
    find_by(email_account_id: account_id, thread_id: thread_id)
  end

  # History turns for Inference (role/content hashes), capped for context window.
  def history_for_inference(limit: Carnelian::OpportunityAnalyzeChat::HISTORY_LIMIT)
    analyze_messages.order(:created_at, :id).last(limit).map do |msg|
      { role: msg.role, content: msg.content }
    end
  end

  def append_turn!(user_content:, assistant_content:)
    transaction do
      analyze_messages.create!(role: "user", content: user_content.to_s)
      analyze_messages.create!(role: "assistant", content: assistant_content.to_s)
    end
  end
end
