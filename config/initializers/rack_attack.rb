# frozen_string_literal: true

# Rate-limit the MCP surface. Discriminators never include the raw Bearer token.
class Rack::Attack
  # Dedicated store so throttles work even when Rails cache is :null_store (test).
  cache.store = ActiveSupport::Cache::MemoryStore.new

  def self.mcp_path?(req)
    path = req.path.to_s
    path == "/mcp" || path.start_with?("/mcp/")
  end

  throttle("mcp/ip", limit: 60, period: 1.minute) do |req|
    req.ip if Rack::Attack.mcp_path?(req)
  end

  throttle("mcp/token", limit: 60, period: 1.minute) do |req|
    next unless Rack::Attack.mcp_path?(req)

    auth = req.get_header("HTTP_AUTHORIZATION").to_s
    next if auth.empty?

    # Fingerprint only — never store or log the raw token.
    Digest::SHA256.hexdigest(auth)[0, 16]
  end

  # Stricter budget for unauthenticated /mcp probes (missing or non-Bearer Authorization).
  # /mcp/health is intentionally open; this still bounds scrape volume from an IP.
  throttle("mcp/unauthenticated", limit: 20, period: 1.minute) do |req|
    next unless Rack::Attack.mcp_path?(req)

    auth = req.get_header("HTTP_AUTHORIZATION").to_s
    next if auth.match?(/\ABearer\s+\S+\z/i)

    req.ip
  end
end

Rails.application.config.middleware.use Rack::Attack
