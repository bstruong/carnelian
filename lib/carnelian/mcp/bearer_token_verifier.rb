# frozen_string_literal: true

require "digest"
require "mcp"

module Carnelian
  module Mcp
    # Static shared-secret verifier for CARNELIAN_MCP_TOKEN.
    # Digests both sides before secure_compare so length cannot leak.
    class BearerTokenVerifier
      def verify(token)
        expected = Carnelian::Mcp.bearer_token
        raise MCP::Server::OAuth::InvalidTokenError, "invalid_token" if expected.empty?

        presented = token.to_s
        raise MCP::Server::OAuth::InvalidTokenError, "invalid_token" if presented.empty?

        presented_digest = Digest::SHA256.digest(presented)
        expected_digest = Digest::SHA256.digest(expected)

        unless ActiveSupport::SecurityUtils.secure_compare(presented_digest, expected_digest)
          raise MCP::Server::OAuth::InvalidTokenError, "invalid_token"
        end

        MCP::Server::OAuth::AccessToken.new(
          token: presented,
          subject: "carnelian-mcp",
          client_id: "carnelian-mcp",
          scopes: [],
        )
      end
    end
  end
end
