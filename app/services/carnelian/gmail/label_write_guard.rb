# frozen_string_literal: true

require "delegate"

module Carnelian
  module Gmail
    module LabelWriteGuard
      ERROR = "Carnelian must not create, rename, or delete Gmail labels"
      LABEL_CRUD = %i[create_user_label update_user_label patch_user_label delete_user_label].freeze
      SYSTEM_LABEL_IDS = %w[INBOX UNREAD SPAM TRASH STARRED IMPORTANT SENT DRAFT CHAT].freeze

      module_function

      def system_label_id?(id)
        token = id.to_s
        SYSTEM_LABEL_IDS.include?(token) || token.start_with?("CATEGORY_")
      end

      def refuse_unknown!(ids, account: nil)
        return if ids.empty?

        reason = "Carnelian refuses unknown Gmail label ids: #{ids.join(', ')}"
        Rails.logger.error({ event: "gmail_label_modify_blocked", account_id: account&.id, reason: reason }.to_json)
        raise ArgumentError, reason
      end

      def refuse!(method_name, account: nil)
        account_id = account.respond_to?(:id) ? account.id : nil
        Rails.logger.error({ event: "gmail_label_write_blocked", method: method_name.to_s, account_id: account_id }.to_json)
        Carnelian::Notifications::NtfyService.notify_gmail_label_blocked!(account_id: account_id, method_name: method_name)
        raise ArgumentError, "#{ERROR} (#{method_name})"
      end

      def log_call!(account:, method_name:, remote_id: nil, add_ids: nil, remove_ids: nil, provenance: nil)
        Rails.logger.info({
          event: "gmail_api", method: method_name.to_s, account_id: account&.id, remote_id: remote_id,
          add_label_ids: add_ids, remove_label_ids: remove_ids, provenance: provenance
        }.compact.to_json)
      end

      class Service < SimpleDelegator
        def initialize(inner, _account = nil)
          super(inner)
        end

        def method_missing(name, *args, **kwargs, &block)
          LabelWriteGuard.refuse!(name) if LabelWriteGuard::LABEL_CRUD.include?(name.to_sym)
          super
        end

        def respond_to_missing?(name, include_private = false)
          super
        end
      end
    end
  end
end
