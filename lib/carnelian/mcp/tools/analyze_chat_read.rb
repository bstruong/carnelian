# frozen_string_literal: true

module Carnelian
  module Mcp
    module Tools
      class AnalyzeChatRead < MCP::Tool
        tool_name "analyze_chat_read"
        description "Return persisted Analyze chat turns for an opportunity."
        annotations(
          read_only_hint: true,
          destructive_hint: false,
          idempotent_hint: true,
          open_world_hint: false
        )
        input_schema(
          properties: {
            opportunity_id: {
              type: "string",
              description: "Catalog id / email_message_id / provider_thread_id"
            },
            limit: {
              type: "integer",
              minimum: 1,
              maximum: 100,
              description: "Max message rows (default 24, max 100)"
            }
          },
          required: [ "opportunity_id" ]
        )

        class << self
          def call(opportunity_id:, limit: nil, server_context: nil)
            lim = OpportunityPresenter.clamp_limit(limit, default: 24, max: 100)

            catalog = Carnelian::OpportunityCatalog.default(year: nil)
            opportunity = catalog.find(opportunity_id)
            unless opportunity
              return OpportunityPresenter.tool_error("Opportunity not found or hidden from outreach queue")
            end

            chat = AnalyzeChat.find_for_opportunity(opportunity)
            messages =
              if chat
                chat.analyze_messages.order(:created_at, :id).last(lim).map do |msg|
                  {
                    "role" => msg.role,
                    "content" => msg.content,
                    "created_at" => OpportunityPresenter.iso8601(msg.created_at)
                  }
                end
              else
                []
              end

            payload = {
              "opportunity_id" => opportunity.id.to_s,
              "thread_id" => opportunity.provider_thread_id.to_s,
              "source" => OpportunityPresenter.source_for(opportunity),
              "messages" => messages
            }
            OpportunityPresenter.json_text(payload)
          rescue ArgumentError => e
            OpportunityPresenter.tool_error(e.message)
          end
        end
      end
    end
  end
end
