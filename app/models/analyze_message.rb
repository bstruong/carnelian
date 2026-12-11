# frozen_string_literal: true

class AnalyzeMessage < ApplicationRecord
  ROLES = %w[user assistant].freeze

  belongs_to :analyze_chat, inverse_of: :analyze_messages

  validates :role, presence: true, inclusion: { in: ROLES }
  validates :content, presence: true
end
