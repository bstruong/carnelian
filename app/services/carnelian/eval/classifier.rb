# frozen_string_literal: true

module Carnelian
  module Eval
    # Read-only label prediction for evals and B2 classify. Never writes Gmail.
    class Classifier
      CLASSIFY_MODEL = "gemma4-12b"
      Result = Struct.new(:labels, :confidence, :model_id, keyword_init: true)

      def self.predict(email_message)
        new(email_message).predict
      end

      def self.model_available?
        return true if Rails.env.test? || ENV["CARNELIAN_OFFLINE_MODE"] == "true" || ENV["BETA_OFFLINE_MODE"] == "true"

        Carnelian::Inference::Factory.live_reachable?
      end

      def initialize(email_message)
        @email_message = email_message
        @account = email_message.email_account
      end

      def predict
        prior = ranker_prediction
        client = inference_client
        return prior if client.nil?

        model_prediction(client, prior)
      rescue StandardError => e
        Rails.logger.warn("[Carnelian::Eval::Classifier] local classify failed: #{e.message}")
        prior
      end

      private

      def ranker_prediction
        decision = Carnelian::DeterministicRanker.new(@email_message).rank
        Result.new(labels: existing_labels(decision.suggested_labels), confidence: decision.confidence.to_f, model_id: "deterministic")
      end

      def model_prediction(client, prior)
        raw = client.chat_completion(model: CLASSIFY_MODEL, messages: messages_for(prior), json_mode: true, temperature: 0.1, max_tokens: 200)
        Result.new(
          labels: existing_labels(raw["labels"] || raw[:labels]),
          confidence: raw["confidence"].to_f.clamp(0.0, 1.0),
          model_id: CLASSIFY_MODEL
        )
      end

      def inference_client
        if Rails.env.test? || ENV["CARNELIAN_OFFLINE_MODE"] == "true" || ENV["BETA_OFFLINE_MODE"] == "true"
          return Carnelian::Inference::Factory.mock_client
        end
        return Carnelian::Inference::Client.new(timeout: 10) if Carnelian::Inference::Factory.live_reachable?

        nil
      end

      def existing_labels(names)
        allowed = @account.gmail_labels.pluck(:name)
        Array(names).map { |name| name.to_s.strip }.reject(&:blank?).uniq.select { |name| allowed.include?(name) }
      end

      def messages_for(prior)
        names = @account.gmail_labels.order(:name).pluck(:name)
        [
          { role: "system", content: "Classify into existing Gmail labels only. Never invent labels. Return JSON {\"labels\":[],\"confidence\":0.0}. Allowed: #{names.join(", ")}" },
          { role: "user", content: "Ranker prior labels: #{prior.labels.join(", ").presence || "(none)"}\nRanker prior confidence: #{prior.confidence}\nFrom: #{@email_message.sender}\nSubject: #{@email_message.subject}\nSnippet: #{@email_message.snippet}" }
        ]
      end
    end
  end
end
