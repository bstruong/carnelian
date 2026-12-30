# frozen_string_literal: true

module Carnelian
  # Best-effort LLM enrichment after deterministic routing. Never changes destination.
  class EnrichmentService
    attr_reader :triage_record, :account

    def initialize(triage_record)
      @triage_record = triage_record
      @account = triage_record.email_account
    end

    def enrich!
      return triage_record unless truthy?(account.settings_data["llm_enrichment_enabled"])
      return triage_record if offline?

      client = live_client
      return triage_record if client.nil?

      model = account.settings_data["model_preset"].presence || Carnelian::DEFAULT_MODEL_PRESET
      result = client.chat_completion(
        model: model,
        messages: [
          { role: "system", content: system_prompt },
          { role: "user", content: user_prompt }
        ],
        json_mode: true
      )

      triage_record.update!(
        summary: result["summary"].to_s.presence || triage_record.summary,
        risk_indicators_data: Array(result["risk_indicators"]),
        action_items_data: Array(result["action_items"]),
        enrichment_model_id: model
      )
      triage_record
    rescue StandardError => e
      Rails.logger.warn("[Carnelian::EnrichmentService] enrichment skipped: #{e.message}")
      triage_record
    end

    private

    def offline?
      ENV["CARNELIAN_OFFLINE_MODE"] == "true" || ENV["BETA_OFFLINE_MODE"] == "true"
    end

    # Production/homelab: only enrich when Watchtower is reachable. Never use MockClient
    # to invent enrichment outside tests.
    def live_client
      return Carnelian::Inference::Factory.mock_client if prefer_mock_inference?

      unless Carnelian::Inference::Factory.live_reachable?
        endpoint = Carnelian::Inference::Client.resolved_base_url
        Rails.logger.warn(
          "[Carnelian::EnrichmentService] Inference unreachable at #{endpoint}; enrichment skipped"
        )
        Carnelian::Notifications::NtfyService.notify_inference_unreachable!(endpoint: endpoint)
        return nil
      end

      Carnelian::Notifications::NtfyService.clear_inference_unreachable_alert!
      begin
        Carnelian::Inference::Client.new
      rescue StandardError => e
        Rails.logger.warn("[Carnelian::EnrichmentService] live_client failed: #{e.message}")
        nil
      end
    end

    # Offline mode and the test suite use MockClient. Live dogfood must never
    # silently stub when JARVIS/inference is down.
    def prefer_mock_inference?
      offline? || Rails.env.test?
    end

    def system_prompt
      <<~PROMPT
        You enrich an already-routed email for Carnelian. Do NOT choose folders or destinations.
        Return strict JSON:
        {
          "summary": "<one sentence>",
          "risk_indicators": ["..."],
          "action_items": [
            { "task": "...", "owner": "...", "deadline": "...", "context": "..." }
          ]
        }
      PROMPT
    end

    def user_prompt
      msg = triage_record.email_message
      <<~TEXT
        Destination: #{triage_record.destination}
        From: #{msg.sender}
        Subject: #{msg.subject}
        Snippet: #{msg.snippet}
        Body: #{msg.body_plain.to_s.truncate(3000)}
      TEXT
    end

    def truthy?(value)
      value == true || value.to_s == "true" || value.to_s == "1"
    end
  end
end
