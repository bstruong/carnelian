# frozen_string_literal: true

require "test_helper"

class Carnelian::Mcp::BearerTokenVerifierTest < ActiveSupport::TestCase
  setup do
    @previous = ENV["CARNELIAN_MCP_TOKEN"]
    ENV["CARNELIAN_MCP_TOKEN"] = "expected-secret"
    @verifier = Carnelian::Mcp::BearerTokenVerifier.new
  end

  teardown do
    if @previous
      ENV["CARNELIAN_MCP_TOKEN"] = @previous
    else
      ENV.delete("CARNELIAN_MCP_TOKEN")
    end
  end

  test "accepts matching token" do
    token = @verifier.verify("expected-secret")
    assert_equal "carnelian-mcp", token.subject
  end

  test "rejects wrong token" do
    assert_raises(MCP::Server::OAuth::InvalidTokenError) do
      @verifier.verify("other")
    end
  end

  test "rejects when env token blank" do
    ENV["CARNELIAN_MCP_TOKEN"] = ""
    assert_raises(MCP::Server::OAuth::InvalidTokenError) do
      @verifier.verify("expected-secret")
    end
  end
end
