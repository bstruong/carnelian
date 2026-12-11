# frozen_string_literal: true

require "mcp"

module Carnelian
  module Mcp
    SERVER_NAME = "carnelian"
    SERVER_VERSION = "0.1.0"

    module_function

    # Preferred: ENV["CARNELIAN_MCP_TOKEN"] (k8s Secret). Fallback: credentials dig(:mcp, :token).
    def bearer_token
      env_token = ENV["CARNELIAN_MCP_TOKEN"].to_s
      return env_token if env_token.present?

      Rails.application.credentials.dig(:mcp, :token).to_s
    rescue ActiveSupport::EncryptedFile::MissingKeyError, ArgumentError
      ""
    end

    def allowed_hosts
      hosts = [
        "www.example.com", # Rails integration-test default host
        "example.com",
        "carnelian-mcp",
        "127.0.0.1",
        "localhost"
      ]
      hosts.concat(ENV.fetch("CARNELIAN_MCP_ALLOWED_HOSTS", "").split(",").map(&:strip).reject(&:empty?))
      hosts.uniq
    end

    def tools
      [
        Tools::OpportunitiesSearch,
        Tools::OpportunityThreadDetail,
        Tools::AnalyzeChatRead,
        Tools::SyncStatus
      ]
    end

    def build_server
      MCP::Server.new(
        name: SERVER_NAME,
        title: "Carnelian MCP",
        version: SERVER_VERSION,
        instructions: "Read-only Gmail opportunity tools for Carnelian. Writes deferred.",
        tools: tools,
      )
    end

    def build_transport(server = build_server)
      MCP::Server::Transports::StreamableHTTPTransport.new(
        server,
        token_verifier: BearerTokenVerifier.new,
        allowed_hosts: allowed_hosts,
        # Stateless keeps Tailscale/k8s single-replica simple and survives route reload in development.
        stateless: true,
        enable_json_response: true,
      )
    end

    def rack_app
      RackApp.new(build_transport)
    end
  end
end
