# frozen_string_literal: true

require "json"

module Carnelian
  module Mcp
    # Thin Rack wrapper: unauthenticated GET /mcp/health, then Streamable HTTP transport.
    # Plan lock: health is liveness only (no secrets, no DB write). Bearer protects /mcp itself.
    class RackApp
      HEALTH_BODY = { ok: true }.freeze

      def initialize(transport)
        @transport = transport
      end

      def call(env)
        request = Rack::Request.new(env)
        return health_response if health_request?(request)

        @transport.call(env)
      end

      private

      def health_request?(request)
        request.get? && request.path_info == "/health"
      end

      def health_response
        [
          200,
          {
            "content-type" => "application/json",
            "cache-control" => "no-store"
          },
          [ HEALTH_BODY.to_json ]
        ]
      end
    end
  end
end
