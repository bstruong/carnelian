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

      def refuse_unknown!(ids)
        raise ArgumentError, "Carnelian refuses unknown Gmail label ids: #{ids.join(', ')}" if ids.any?
      end

      def refuse!(method_name)
        raise ArgumentError, "#{ERROR} (#{method_name})"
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
