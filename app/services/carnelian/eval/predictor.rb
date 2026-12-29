# frozen_string_literal: true

module Carnelian
  module Eval
    # Wraps B2's read-only classifier when present; otherwise DeterministicRanker.
    class Predictor
      Prediction = Struct.new(:labels, :confidence, :model_id, :needs_review, keyword_init: true)

      def self.predict(email_message, threshold: threshold_for(email_message.email_account))
        raw = classify(email_message)
        confidence = raw[:confidence].to_f
        Prediction.new(
          labels: Array(raw[:labels]).map(&:to_s),
          confidence: confidence,
          model_id: raw[:model_id].to_s.presence || "deterministic",
          needs_review: confidence < threshold
        )
      end

      def self.classify(email_message)
        if defined?(Carnelian::Eval::Classifier)
          result = Carnelian::Eval::Classifier.predict(email_message)
          { labels: result.labels, confidence: result.confidence, model_id: result.model_id }
        else
          decision = Carnelian::DeterministicRanker.new(email_message).rank
          { labels: decision.suggested_labels, confidence: decision.confidence, model_id: "deterministic" }
        end
      end
      private_class_method :classify

      def self.threshold_for(account)
        if defined?(Carnelian::ConfidenceThreshold)
          Carnelian::ConfidenceThreshold.value(account)
        else
          raw = ENV["CARNELIAN_CONFIDENCE_THRESHOLD"].presence
          (raw || EmailAccount::DEFAULT_SETTINGS.fetch("auto_label_threshold")).to_f
        end
      end
    end
  end
end
