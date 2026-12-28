# frozen_string_literal: true

module Carnelian
  # Read-only sync of Gmail user labels. Never creates labels.
  class LabelInventorySync
    def initialize(account)
      @account = account
    end

    def sync!
      @account.seed_null_category_mappings!
      rows = Array(@account.client.list_labels)
      seen = rows.map { |row| row[:gmail_label_id].to_s }

      rows.each do |row|
        record = @account.gmail_labels.find_or_initialize_by(gmail_label_id: row[:gmail_label_id].to_s)
        record.name = row[:name].to_s
        record.save!
      end

      @account.gmail_labels.where.not(gmail_label_id: seen).delete_all
      @account.category_label_mappings.where.not(gmail_label_id: [ nil, *seen ]).update_all(gmail_label_id: nil)
      seen
    end
  end
end
