# frozen_string_literal: true

class CategoryLabelMapping < ApplicationRecord
  belongs_to :email_account

  validates :internal_category, presence: true, uniqueness: { scope: :email_account_id }
  validates :internal_category, inclusion: { in: Carnelian::InternalCategories::ALL }
  validate :gmail_label_id_must_exist_in_inventory, if: -> { gmail_label_id.present? }

  def mapped?
    gmail_label_id.present?
  end

  private

  def gmail_label_id_must_exist_in_inventory
    return if email_account&.gmail_labels&.exists?(gmail_label_id: gmail_label_id)

    errors.add(:gmail_label_id, "must match a synced Gmail label on this account")
  end
end
