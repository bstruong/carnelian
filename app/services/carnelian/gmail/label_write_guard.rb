# frozen_string_literal: true

require "delegate"

module Carnelian
  module Gmail
    # Block Gmail label create/rename/delete. Modify stays allowed for existing ids.
    module LabelWriteGuard
      ERROR = "Carnelian must not create, rename, or delete Gmail labels"
      LABEL_CRUD = %i[create_user_label update_user_label patch_user_label delete_user_label].freeze
      SYSTEM_LABEL_IDS = %w[INBOX UNREAD SPAM TRASH STARRED IMPORTANT SENT DRAFT CHAT].freeze

      module_function

      def system_label_id?(id)
        token = id.to_s
        SYSTEM_LABEL_IDS.include?(token) || token.start_with?("CATEGORY_")
      end

      def refuse!(account:, method_name:)
        account_id = account.respond_to?(:id) ? account.id : nil
        caller_name = app_caller
        Rails.logger.error({ event: "gmail_label_write_blocked", method: method_name.to_s, account_id: account_id, caller: caller_name }.to_json)
        Carnelian::Notifications::NtfyService.notify_gmail_label_blocked!(account_id: account_id, method_name: method_name)
        raise ArgumentError, "#{ERROR} (#{method_name})"
      end

      def refuse_modify!(account:, method_name:, reason:)
        account_id = account.respond_to?(:id) ? account.id : nil
        Rails.logger.error({ event: "gmail_label_modify_blocked", method: method_name.to_s, account_id: account_id, reason: reason, caller: app_caller }.to_json)
        Carnelian::Notifications::NtfyService.notify_gmail_label_blocked!(account_id: account_id, method_name: method_name)
        raise ArgumentError, reason
      end

      def log_call!(account:, method_name:, remote_id: nil, add_ids: nil, remove_ids: nil, reason: nil, provenance: nil)
        account_id = account.respond_to?(:id) ? account.id : nil
        Rails.logger.info({
          event: "gmail_api",
          method: method_name.to_s,
          account_id: account_id,
          remote_id: remote_id,
          add_label_ids: add_ids,
          remove_label_ids: remove_ids,
          reason: reason,
          provenance: provenance,
          caller: app_caller
        }.compact.to_json)
      end

      def app_caller
        caller_locations(1, 16).find { |loc| loc.path.to_s.include?("/app/") || loc.path.to_s.include?("/lib/") }&.label
      end

      class Service < SimpleDelegator
        def initialize(inner, account)
          super(inner)
          @account = account
        end

        def method_missing(name, *args, **kwargs, &block)
          LabelWriteGuard.log_call!(account: @account, method_name: name, remote_id: args[1])
          LabelWriteGuard.refuse!(account: @account, method_name: name) if LabelWriteGuard::LABEL_CRUD.include?(name.to_sym)
          super
        end

        def respond_to_missing?(name, include_private = false)
          super
        end
      end
    end
  end
end
