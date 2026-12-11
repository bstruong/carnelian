# frozen_string_literal: true

module Carnelian
  module Mcp
    # Shared JSON shapes for opportunity MCP payloads. Always includes required `source`.
    module OpportunityPresenter
      BODY_PLAIN_CAP = 3_000

      module_function

      def source_for(opportunity)
        account_id = opportunity.email_account_id.to_i
        account = account_id.positive? ? EmailAccount.find_by(id: account_id) : nil
        mailbox = opportunity.mailbox_email.presence || account&.email.to_s

        {
          "email_account_id" => account_id,
          "mailbox_email" => mailbox.to_s,
          "account_name" => account&.name
        }
      end

      def summary(opportunity)
        {
          "id" => opportunity.id.to_s,
          "company" => opportunity.company,
          "role" => opportunity.role,
          "from_name" => opportunity.from_name,
          "from_email" => opportunity.from_email,
          "kind" => opportunity.kind,
          "signal" => opportunity.signal,
          "subject" => opportunity.subject,
          "snippet" => opportunity.snippet,
          "received_at" => iso8601(opportunity.received_at),
          "received_label" => opportunity.received_label,
          "needs_confirm" => !!opportunity.needs_confirm,
          "provider_thread_id" => opportunity.provider_thread_id,
          "message_count" => opportunity.message_count.to_i,
          "email_account_id" => opportunity.email_account_id,
          "mailbox_email" => opportunity.mailbox_email,
          "source" => source_for(opportunity)
        }
      end

      def message_row(message, include_full_body: false)
        body = message.body_plain.to_s
        body = body.truncate(BODY_PLAIN_CAP) unless include_full_body

        {
          "id" => message.id,
          "remote_id" => message.remote_id,
          "from" => message.sender,
          "subject" => message.subject,
          "received_at" => iso8601(message.received_at),
          "snippet" => Carnelian::OpportunityCatalog.plain_preview(message.snippet),
          "body_plain" => body
        }
      end

      def iso8601(time)
        time&.iso8601
      end

      def parse_year(raw)
        return Carnelian::OpportunityCatalog::DEFAULT_YEAR if raw.nil? || (raw.respond_to?(:empty?) && raw.empty?)

        if raw.is_a?(String)
          return nil if raw.casecmp("all").zero?
          raise ArgumentError, "invalid year: #{raw.inspect}" unless raw.match?(/\A-?\d+\z/)

          value = raw.to_i
        elsif raw.is_a?(Numeric)
          value = raw.to_i
        else
          raise ArgumentError, "invalid year: #{raw.inspect}"
        end

        raise ArgumentError, "invalid year: #{raw.inspect}" unless value.positive?

        value
      end

      def clamp_limit(raw, default:, max:)
        return default if raw.nil?

        value = Integer(raw)
        raise ArgumentError, "limit must be positive" if value < 1

        [ value, max ].min
      rescue ArgumentError, TypeError
        raise ArgumentError, "invalid limit: #{raw.inspect}"
      end

      def clamp_offset(raw)
        return 0 if raw.nil?

        value = Integer(raw)
        raise ArgumentError, "offset must be >= 0" if value.negative?

        value
      rescue ArgumentError, TypeError
        raise ArgumentError, "invalid offset: #{raw.inspect}"
      end

      def json_text(payload)
        MCP::Tool::Response.new([
          {
            type: "text",
            text: JSON.generate(payload)
          }
        ])
      end

      def tool_error(message)
        MCP::Tool::Response.new([
          {
            type: "text",
            text: message.to_s
          }
        ], error: true)
      end
    end
  end
end
