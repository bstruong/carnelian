# frozen_string_literal: true

require "json"

module Carnelian
  # Dry-run remapping of the 8 legacy Carnelian Gmail labels (L4/PR8).
  # Does not modify Gmail or delete labels. Applications is live — not in LEGACY.
  class LegacyRelabelService
    # Legacy label → target flat label, or nil to strip (mute / uncategorized).
    RELABEL_MAP = {
      "Briefing" => "Digests",
      "Ignore" => nil,
      "Focus" => nil,
      "Hold" => nil,
      "Ops" => nil,
      "People" => nil,
      "Shipping" => nil,
      "Receipts" => nil
    }.freeze

    Result = Struct.new(:per_label, :sample_remote_ids, :artifact_path, keyword_init: true)

    def initialize(account)
      @account = account
    end

    def dry_run!(artifact_dir: default_artifact_dir)
      counts = Carnelian::GmailLabels::LEGACY.index_with { 0 }
      samples = Hash.new { |h, k| h[k] = [] }

      @account.email_messages.find_each do |message|
        labels = Array(message.remote_labels_data)
        RELABEL_MAP.each_key do |legacy|
          next unless labels.include?(legacy)

          counts[legacy] += 1
          samples[legacy] << message.remote_id if samples[legacy].size < 5
        end
      end

      path = write_artifact!(artifact_dir, counts, samples)
      Result.new(per_label: counts, sample_remote_ids: samples, artifact_path: path)
    end

    private

    def default_artifact_dir
      Pathname(ENV.fetch("CARNELIAN_ARTIFACT_DIR", Rails.root.join("tmp/carnelian-artifacts")))
    end

    def write_artifact!(artifact_dir, counts, samples)
      dir = Pathname(artifact_dir)
      dir.mkpath
      path = dir.join("legacy_relabel_dry_run_account_#{@account.id}_#{Time.current.utc.strftime('%Y%m%dT%H%M%SZ')}.json")
      path.write(JSON.pretty_generate(
        mode: "dry_run",
        account_id: @account.id,
        map: RELABEL_MAP,
        per_label_counts: counts,
        sample_remote_ids: samples
      ))
      path.to_s
    end
  end
end
