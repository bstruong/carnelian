# frozen_string_literal: true

module Carnelian
  module Mcp
    module Tools
      class OpportunitiesSearch < MCP::Tool
        tool_name "opportunities_search"
        description "List / filter the default Job Opportunities queue (human outreach)."
        annotations(
          read_only_hint: true,
          destructive_hint: false,
          idempotent_hint: true,
          open_world_hint: false
        )
        input_schema(
          properties: {
            year: {
              description: "Calendar year filter, or \"all\". Default 2026.",
              oneOf: [
                { type: "integer", minimum: 1 },
                { type: "string" }
              ]
            },
            query: {
              type: "string",
              description: "Case-insensitive match on company, role, subject, from_email, snippet"
            },
            signal: {
              type: "string",
              enum: %w[high medium low],
              description: "Optional signal filter"
            },
            needs_confirm: {
              type: "boolean",
              description: "Optional needs_confirm filter"
            },
            limit: {
              type: "integer",
              minimum: 1,
              maximum: 100,
              description: "Max rows (default 25, max 100)"
            },
            offset: {
              type: "integer",
              minimum: 0,
              description: "Pagination offset (default 0)"
            }
          }
        )

        class << self
          def call(year: nil, query: nil, signal: nil, needs_confirm: nil, limit: nil, offset: nil, server_context: nil)
            parsed_year = OpportunityPresenter.parse_year(year)
            lim = OpportunityPresenter.clamp_limit(limit, default: 25, max: 100)
            off = OpportunityPresenter.clamp_offset(offset)

            if signal && !%w[high medium low].include?(signal.to_s)
              return OpportunityPresenter.tool_error("invalid signal: #{signal.inspect}")
            end

            catalog = Carnelian::OpportunityCatalog.default(year: parsed_year)
            rows = catalog.all
            rows = filter_query(rows, query)
            rows = rows.select { |row| row.signal.to_s == signal.to_s } if signal
            unless needs_confirm.nil?
              want = ActiveModel::Type::Boolean.new.cast(needs_confirm)
              rows = rows.select { |row| !!row.needs_confirm == want }
            end

            page = rows.drop(off).take(lim)
            OpportunityPresenter.json_text(page.map { |row| OpportunityPresenter.summary(row) })
          rescue ArgumentError => e
            OpportunityPresenter.tool_error(e.message)
          end

          private

          def filter_query(rows, query)
            needle = query.to_s.strip.downcase
            return rows if needle.blank?

            rows.select do |row|
              [ row.company, row.role, row.subject, row.from_email, row.snippet ]
                .map { |v| v.to_s.downcase }
                .any? { |hay| hay.include?(needle) }
            end
          end
        end
      end
    end
  end
end
