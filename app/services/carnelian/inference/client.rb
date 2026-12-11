# frozen_string_literal: true

require "faraday"
require "json"

module Carnelian
  module Inference
    # HTTP client for an OpenAI-compatible inference endpoint.
    # Prefer CARNELIAN_INFERENCE_URL or OPENAI_BASE_URL in the environment.
    class Client
      DEFAULT_BASE_URL = "http://127.0.0.1:8080/v1"

      attr_reader :base_url, :timeout

      # Shared resolution for Client + Factory.live_reachable? (CARNELIAN → BETA → OPENAI → default).
      def self.resolved_base_url
        (
          ENV["CARNELIAN_INFERENCE_URL"].presence ||
          ENV["BETA_INFERENCE_URL"].presence ||
          ENV["OPENAI_BASE_URL"].presence ||
          DEFAULT_BASE_URL
        ).to_s.chomp("/")
      end

      def initialize(base_url: nil, timeout: 45)
        @base_url = (base_url.presence || self.class.resolved_base_url).chomp("/")
        @timeout = timeout
      end

      def chat_completion(model:, messages:, json_mode: true, temperature: 0.1, max_tokens: 450)
        conn = Faraday.new(url: base_url) do |f|
          f.options.timeout = timeout
          f.options.open_timeout = 5
          f.headers["Content-Type"] = "application/json"
          f.adapter Faraday.default_adapter
        end

        body = {
          model: model,
          messages: messages,
          temperature: temperature,
          max_tokens: max_tokens,
          chat_template_kwargs: {
            "thinking" => false,
            "enable_thinking" => false
          }
        }

        body[:response_format] = { type: "json_object" } if json_mode

        res = conn.post("chat/completions", body.to_json)

        unless res.success?
          raise "Inference request failed with status #{res.status}: #{res.body}"
        end

        parsed = JSON.parse(res.body)
        raw_content = parsed.dig("choices", 0, "message", "content").to_s.strip

        if json_mode
          clean_json = raw_content.gsub(/\A```(?:json)?\s*/i, "").gsub(/\s*```\z/, "").strip
          JSON.parse(clean_json)
        else
          raw_content
        end
      end
    end
  end
end
