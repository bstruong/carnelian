# frozen_string_literal: true

require "test_helper"
require "socket"

class InferenceAuthTest < ActiveSupport::TestCase
  ENV_KEYS = %w[CARNELIAN_INFERENCE_API_KEY OPENAI_API_KEY CARNELIAN_INFERENCE_URL].freeze

  setup do
    @previous_env = ENV_KEYS.to_h { |key| [key, ENV[key]] }
    ENV_KEYS.each { |key| ENV.delete(key) }
    @requests = []
    @status = [200]
    @original_faraday = Faraday.method(:new)
    original = @original_faraday
    requests = @requests
    status = @status
    Faraday.define_singleton_method(:new) do |*args, **kwargs, &block|
      original.call(*args, **kwargs) do |conn|
        block&.call(conn)
        stubs = Faraday::Adapter::Test::Stubs.new
        stubs.post("/v1/chat/completions") do |env|
          requests << [env.url.path, env.request_headers["Authorization"], env.request_headers.key?("Authorization")]
          [200, {}, { choices: [{ message: { content: "ok" } }] }.to_json]
        end
        stubs.get("/v1/models") do |env|
          requests << [env.url.path, env.request_headers["Authorization"], env.request_headers.key?("Authorization")]
          [status[0], {}, { data: [] }.to_json]
        end
        conn.adapter :test, stubs
      end
    end
  end

  teardown do
    Faraday.define_singleton_method(:new, @original_faraday)
    @previous_env.each { |key, value| ENV[key] = value }
    @server&.close
  end

  test "sends configured bearer key with chat completions" do
    ENV["CARNELIAN_INFERENCE_API_KEY"] = "primary-test-key"
    ENV["OPENAI_API_KEY"] = "fallback-test-key"

    complete
    assert_equal [["/v1/chat/completions", "Bearer primary-test-key", true]], @requests

    ENV["CARNELIAN_INFERENCE_API_KEY"] = " "
    complete
    complete(api_key: "explicit-test-key")
    assert_equal ["Bearer primary-test-key", "Bearer fallback-test-key", "Bearer explicit-test-key"],
      @requests.map { |request| request[1] }
  end

  test "omits authorization from chat completions without a key" do
    complete
    ENV["CARNELIAN_INFERENCE_API_KEY"] = ""
    ENV["OPENAI_API_KEY"] = " "
    complete

    assert_equal [["/v1/chat/completions", nil, false]] * 2, @requests
  end

  test "sends bearer key when probing authenticated inference" do
    start_server
    ENV["OPENAI_API_KEY"] = "fallback-test-key"
    assert Carnelian::Inference::Factory.live_reachable?

    ENV["CARNELIAN_INFERENCE_API_KEY"] = "primary-test-key"
    assert Carnelian::Inference::Factory.live_reachable?
    assert_equal [
      ["/v1/models", "Bearer fallback-test-key", true],
      ["/v1/models", "Bearer primary-test-key", true]
    ], @requests

    @status[0] = 401
    assert_not Carnelian::Inference::Factory.live_reachable?
  end

  test "probes inference without authorization when no key is set" do
    start_server
    assert Carnelian::Inference::Factory.live_reachable?
    ENV["CARNELIAN_INFERENCE_API_KEY"] = ""
    ENV["OPENAI_API_KEY"] = ""
    assert Carnelian::Inference::Factory.live_reachable?

    assert_empty @requests
  end

  private

  def complete(**options)
    client = Carnelian::Inference::Client.new(base_url: "https://inference.example.com/v1", **options)
    assert_equal "ok", client.chat_completion(model: "test-model", messages: [], json_mode: false)
  end

  def start_server
    @server = TCPServer.new("127.0.0.1", 0)
    ENV["CARNELIAN_INFERENCE_URL"] = "http://127.0.0.1:#{@server.addr[1]}/v1"
  end
end
