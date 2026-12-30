# frozen_string_literal: true

module Carnelian
  module Eval
    # Latest eval metrics for the accuracy stats screen (B3). Nil until a run exists.
    class StatsSnapshot
      def self.latest(path = ENV["CARNELIAN_EVAL_REPORT_PATH"])
        return nil if path.to_s.strip.empty?

        file = Pathname(path)
        return nil unless file.file?

        JSON.parse(file.read)
      rescue JSON::ParserError
        raise Gate::Error, "eval report is not valid JSON"
      end
    end
  end
end
