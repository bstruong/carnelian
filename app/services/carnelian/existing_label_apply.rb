# frozen_string_literal: true

module Carnelian
  # Adds existing account Gmail labels by immutable id. Never creates labels,
  # never archives, and never removes Keep/system labels.
  class ExistingLabelApply
    def initialize(account)
      @account = account
    end

    def apply!(email_message, labels:, previously_applied: nil)
      add_ids = ids_for(labels)
      prior_ids = Array(previously_applied).map(&:to_s)
      confirmed = []
      newly = []
      unless add_ids.empty?
        confirmed = Array(@account.client.apply_label_ids(
          remote_id: email_message.remote_id, add_ids: add_ids, remove_ids: [], provenance_ids: prior_ids
        )).map(&:to_s)
        newly = Array(@account.client.last_newly_applied_ids).map(&:to_s)
      end
      if newly.any?
        current = email_message.remote_labels_data
        email_message.update!(remote_labels_data: (current + newly).uniq)
      end
      { add_labels: ((prior_ids & confirmed) + newly).uniq, remove_labels: [] }
    end

    def ids_for(labels)
      names = Array(labels).map(&:to_s)
      @account.gmail_labels.where(name: names).pluck(:gmail_label_id).map(&:to_s).uniq.reject do |id|
        Carnelian::Gmail::LabelWriteGuard.system_label_id?(id)
      end
    end
  end
end
