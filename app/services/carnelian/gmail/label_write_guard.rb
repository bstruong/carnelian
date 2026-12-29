# frozen_string_literal: true

require "delegate"

module Carnelian
  module Gmail
    module LabelWriteGuard
      ERROR = "Carnelian must not create, rename, or delete Gmail labels"
      LABEL_CRUD = %i[create_user_label update_user_label patch_user_label delete_user_label].freeze
      SYSTEM_LABEL_IDS = %w[INBOX UNREAD SPAM TRASH STARRED IMPORTANT SENT DRAFT CHAT].freeze
      USER_ARCHIVE = "user_archive"

      module_function

      def system_label_id?(id)
        token = id.to_s
        SYSTEM_LABEL_IDS.include?(token) || token.start_with?("CATEGORY_")
      end

      def refuse_unknown!(ids, account: nil, remote_id: nil, add_ids: nil, remove_ids: nil, provenance: nil)
        return if ids.empty?

        refuse_modify!(account: account, method_name: "users.messages.modify", remote_id: remote_id,
                       add_ids: add_ids, remove_ids: remove_ids, provenance: provenance,
                       reason: "Carnelian refuses unknown Gmail label ids: #{ids.join(', ')}")
      end

      def refuse!(method_name, account: nil)
        refuse_modify!(account: account, method_name: method_name, reason: "#{ERROR} (#{method_name})")
      end

      def refuse_unless_user_archive!(reason, account:, remote_id:)
        return if reason.to_s == USER_ARCHIVE

        refuse_modify!(account: account, method_name: "users.messages.modify", remote_id: remote_id,
                       add_ids: [], remove_ids: [ "INBOX" ], provenance: [ reason.to_s ],
                       reason: "Carnelian may remove INBOX only for user_archive")
      end

      def refuse_modify!(account:, method_name:, reason:, remote_id: nil, add_ids: nil, remove_ids: nil, provenance: nil)
        log_call!(account: account, method_name: method_name, remote_id: remote_id, add_ids: add_ids,
                  remove_ids: remove_ids, reason: reason, provenance: provenance, level: :error)
        Carnelian::Notifications::NtfyService.notify_gmail_label_blocked!(account_id: account&.id, method_name: method_name)
        raise ArgumentError, reason
      end

      def log_call!(account:, method_name:, remote_id: nil, add_ids: nil, remove_ids: nil, reason: nil, provenance: nil, level: :info)
        Rails.logger.public_send(level, {
          event: "gmail_api", method: method_name.to_s, account_id: account&.id, remote_id: remote_id,
          add_label_ids: add_ids, remove_label_ids: remove_ids, reason: reason, provenance: provenance
        }.to_json)
      end

      class Service < SimpleDelegator
        attr_accessor :call_reason, :call_provenance

        def initialize(inner, account = nil)
          super(inner)
          @account = account
        end

        def with_call_context(reason:, provenance: nil)
          self.call_reason, self.call_provenance = reason, provenance
          yield
        ensure
          self.call_reason = self.call_provenance = nil
        end

        def method_missing(name, *args, **kwargs, &block)
          LabelWriteGuard.refuse!(name, account: @account) if LabelWriteGuard::LABEL_CRUD.include?(name.to_sym)
          req = args.find { |arg| arg.respond_to?(:add_label_ids) }
          remote_id = (args[1] if args[0].to_s == "me" && args[1].is_a?(String))
          remote_id ||= Array(req.ids).join(",") if req.respond_to?(:ids)
          LabelWriteGuard.log_call!(account: @account, method_name: name, remote_id: remote_id,
                                    add_ids: req&.add_label_ids, remove_ids: req&.remove_label_ids,
                                    reason: call_reason || name.to_s, provenance: call_provenance)
          super
        end

        def respond_to_missing?(name, include_private = false)
          super
        end
      end
    end
  end
end
