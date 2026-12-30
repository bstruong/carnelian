# frozen_string_literal: true

module Carnelian
  module Eval
    # Blocks a live change when golden-set accuracy regresses past tolerance.
    class Gate
      class Error < StandardError; end
      class Regression < Error; end

      DEFAULT_TOLERANCE = 0.01

      def self.call(path: ENV["CARNELIAN_GOLDEN_SET_PATH"], threshold: nil,
                    report_path: ENV["CARNELIAN_EVAL_REPORT_PATH"],
                    baseline_path: ENV["CARNELIAN_EVAL_BASELINE_PATH"],
                    accept_baseline: ENV["CARNELIAN_EVAL_ACCEPT_BASELINE"] == "true")
        report = Runner.call(path: path, threshold: threshold)
        write_json(require_path(report_path, "CARNELIAN_EVAL_REPORT_PATH"), public_report(report))
        baseline = read_baseline(require_path(baseline_path, "CARNELIAN_EVAL_BASELINE_PATH"))
        if baseline.nil?
          raise Error, "eval baseline is missing" unless accept_baseline

          write_json(baseline_path, public_report(report))
          return report.merge(gated: true, baseline_written: true)
        end

        drop = baseline.fetch("accuracy").to_f - report[:accuracy]
        if drop > tolerance
          raise Regression, format("accuracy dropped %.4f beyond tolerance %.4f", drop, tolerance)
        end

        write_json(baseline_path, public_report(report)) if accept_baseline
        report.merge(gated: true, drop: drop, tolerance: tolerance)
      end

      def self.tolerance
        raw = ENV["CARNELIAN_EVAL_TOLERANCE"].presence
        raw ? raw.to_f : DEFAULT_TOLERANCE
      end

      def self.public_report(report)
        report.slice(:n, :accuracy, :needs_review_rate, :per_label, :threshold, :model_id)
      end
      private_class_method :public_report

      def self.read_baseline(path)
        file = Pathname(path)
        return nil unless file.file?

        JSON.parse(file.read)
      end
      private_class_method :read_baseline

      def self.require_path(path, name)
        return path unless path.to_s.strip.empty?

        file = name == "CARNELIAN_EVAL_REPORT_PATH" ? "latest-report.json" : "baseline.json"
        Rails.root.join("tmp/carnelian-eval", file).to_s
      end
      private_class_method :require_path

      def self.write_json(path, payload)
        file = Pathname(path).expand_path
        refuse_tracked_tree!(file)
        file.dirname.mkpath
        file.write(JSON.pretty_generate(payload))
      end
      private_class_method :write_json

      def self.refuse_tracked_tree!(file)
        root = Rails.root.expand_path
        return unless file.to_s.start_with?("#{root}/")
        return if file.to_s.start_with?("#{root}/tmp/")

        raise Error, "eval artifacts must live outside the git work tree"
      end
      private_class_method :refuse_tracked_tree!
    end
  end
end
