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

    # Remove previously applied category ids, then add the new existing labels.
    def move!(email_message, labels:, previously_applied: nil)
      add_ids = ids_for(labels)
      prior_ids = known_ids(previously_applied)
      remove_ids = (prior_ids - add_ids).reject { |id| protected_or_system?(id) }
      confirmed = []
      newly = []
      unless add_ids.empty? && remove_ids.empty?
        confirmed = Array(@account.client.apply_label_ids(
          remote_id: email_message.remote_id, add_ids: add_ids, remove_ids: remove_ids, provenance_ids: prior_ids
        )).map(&:to_s)
        newly = Array(@account.client.last_newly_applied_ids).map(&:to_s)
      end
      removed = remove_ids.reject { |id| confirmed.include?(id) }
      if newly.any? || removed.any?
        current = email_message.remote_labels_data
        email_message.update!(remote_labels_data: (current + newly - removed).uniq)
      end
      { add_labels: ((prior_ids - removed) + newly).uniq, remove_labels: removed }
    end

    def ids_for(labels)
      names = Array(labels).map(&:to_s)
      @account.gmail_labels.where(name: names).pluck(:gmail_label_id).map(&:to_s).uniq.reject do |id|
        Carnelian::Gmail::LabelWriteGuard.system_label_id?(id)
      end
    end

    def known_ids(values)
      Array(values).map(&:to_s).select { |id| @account.gmail_labels.exists?(gmail_label_id: id) }
    end

    def protected_or_system?(label_id)
      name = @account.gmail_labels.find_by(gmail_label_id: label_id)&.name
      @account.protected_label_name?(name) || Carnelian::Gmail::LabelWriteGuard.system_label_id?(label_id)
    end
  end
end
