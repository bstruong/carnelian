# frozen_string_literal: true

module Carnelian
  module Mcp
    module Tools
      class OpportunityThreadDetail < MCP::Tool
        tool_name "opportunity_thread_detail"
        description "Full Gmail thread for one opportunity, oldest → newest."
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
            year: {
              description: "Unused for lookup (member find uses all years). Accepted for parity.",
              oneOf: [
                { type: "integer", minimum: 1 },
                { type: "string" }
              ]
            }
          },
          required: [ "opportunity_id" ]
        )

        class << self
          def call(opportunity_id:, year: nil, server_context: nil)
            # Deep links resolve across years (same as OpportunitiesController#show).
            OpportunityPresenter.parse_year(year) unless year.nil?

            catalog = Carnelian::OpportunityCatalog.default(year: nil)
            opportunity = catalog.find(opportunity_id)
            unless opportunity
              return OpportunityPresenter.tool_error("Opportunity not found or hidden from outreach queue")
            end

            messages = catalog.thread_messages(opportunity)
            payload = {
              "opportunity" => OpportunityPresenter.summary(opportunity),
              "source" => OpportunityPresenter.source_for(opportunity),
              "message_count" => messages.size,
              "messages" => messages.map { |msg| OpportunityPresenter.message_row(msg) }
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
