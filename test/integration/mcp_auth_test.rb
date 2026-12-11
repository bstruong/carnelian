# frozen_string_literal: true

require "test_helper"

class McpAuthTest < ActionDispatch::IntegrationTest
  TOKEN = "test-carnelian-mcp-bearer-token-m1"

  setup do
    @previous_token = ENV["CARNELIAN_MCP_TOKEN"]
    ENV["CARNELIAN_MCP_TOKEN"] = TOKEN
  end

  teardown do
    if @previous_token
      ENV["CARNELIAN_MCP_TOKEN"] = @previous_token
    else
      ENV.delete("CARNELIAN_MCP_TOKEN")
    end
  end

  test "health without Authorization returns ok" do
    get "/mcp/health"
    assert_response :success
    assert_equal({ "ok" => true }, JSON.parse(response.body))
    refute_includes response.body, TOKEN
  end

  test "health with Bearer still returns ok" do
    get "/mcp/health", headers: bearer(TOKEN)
    assert_response :success
    assert_equal({ "ok" => true }, JSON.parse(response.body))
  end

  test "mcp initialize without Authorization returns 401" do
    post "/mcp",
      params: initialize_payload.to_json,
      headers: json_headers
    assert_response :unauthorized
    refute_includes response.body, TOKEN
  end

  test "mcp initialize with bad Bearer returns 401" do
    post "/mcp",
      params: initialize_payload.to_json,
      headers: json_headers.merge(bearer("wrong-token"))
    assert_response :unauthorized
    refute_includes response.body, TOKEN
    refute_includes response.body, "wrong-token"
  end

  test "mcp initialize with good Bearer returns server capabilities" do
    post "/mcp",
      params: initialize_payload.to_json,
      headers: json_headers.merge(bearer(TOKEN))
    assert_response :success

    body = JSON.parse(response.body)
    assert_equal "2.0", body["jsonrpc"]
    assert_equal "carnelian", body.dig("result", "serverInfo", "name")
    refute_includes response.body, TOKEN
  end

  test "mcp tools/list with good Bearer returns tool catalog" do
    post "/mcp",
      params: initialize_payload.to_json,
      headers: json_headers.merge(bearer(TOKEN))
    assert_response :success

    post "/mcp",
      params: {
        jsonrpc: "2.0",
        id: 2,
        method: "tools/list",
        params: {}
      }.to_json,
      headers: json_headers.merge(bearer(TOKEN))
    assert_response :success

    body = JSON.parse(response.body)
    assert body.key?("result")
    names = body.dig("result", "tools").map { |t| t["name"] }
    assert_equal %w[
      analyze_chat_read
      opportunities_search
      opportunity_thread_detail
      sync_status
    ].sort, names.sort
  end

  test "sample request logs never include the bearer token string" do
    logs = capture_logs do
      post "/mcp",
        params: initialize_payload.to_json,
        headers: json_headers.merge(bearer(TOKEN))
    end

    assert_response :success
    refute_includes logs, TOKEN
  end

  private

  def bearer(token)
    { "Authorization" => "Bearer #{token}" }
  end

  def json_headers
    {
      "CONTENT_TYPE" => "application/json",
      "ACCEPT" => "application/json"
    }
  end

  def initialize_payload
    {
      jsonrpc: "2.0",
      id: 1,
      method: "initialize",
      params: {
        protocolVersion: "2025-11-25",
        capabilities: {},
        clientInfo: { name: "carnelian-test", version: "0.0.1" }
      }
    }
  end

  def capture_logs
    io = StringIO.new
    previous = Rails.logger
    Rails.logger = ActiveSupport::Logger.new(io)
    yield
    io.string
  ensure
    Rails.logger = previous
  end
end
