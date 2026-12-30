# frozen_string_literal: true

module Carnelian
  module Eval
    # Runs the classifier against the on-host golden set. Never writes Gmail.
    class Runner
      class Error < StandardError; end

      def self.call(path: ENV["CARNELIAN_GOLDEN_SET_PATH"], threshold: nil)
        examples = GoldenSet.load(path)
        rows = examples.map { |example| score_example(example, threshold) }
        report = Metrics.score(rows)
        used = threshold || Predictor.threshold_for(EmailAccount.find_by(name: examples.first["account"]))
        report.merge(threshold: used, model_id: rows.first[:model_id], rows: rows)
      end

      def self.score_example(example, threshold)
        account = EmailAccount.find_by(name: example["account"])
        raise Error, "golden set account #{example["account"].inspect} is not configured" if account.nil?

        message = build_message(account, example)
        prediction = threshold.nil? ? Predictor.predict(message) : Predictor.predict(message, threshold: threshold)
        {
          id: example["id"],
          gold: example["labels"],
          pred: prediction.labels,
          needs_review: prediction.needs_review,
          model_id: prediction.model_id
        }
      end
      private_class_method :score_example

      def self.build_message(account, example)
        if example["email_message_id"].present?
          found = account.email_messages.find_by(id: example["email_message_id"])
          return found if found
        end

        EmailMessage.new(
          email_account: account,
          remote_id: "eval-#{example["id"]}",
          sender: example["from"],
          subject: example["subject"],
          snippet: example["snippet"].to_s,
          body_plain: example["body"].to_s,
          raw_headers_data: example["headers"] || {},
          remote_labels_data: example["remote_labels"] || []
        )
      end
      private_class_method :build_message
    end
  end
end
