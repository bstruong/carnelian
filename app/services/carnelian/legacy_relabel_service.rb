# frozen_string_literal: true

require "json"

module Carnelian
  # Remap the 8 legacy Carnelian Gmail labels (L4/PR8). APPLY is ADD-only.
  # Applications is live — not in LEGACY.
  # Catalog tokens may be names or Gmail Label_* ids — resolve via label_name_by_id.
  class LegacyRelabelService
    CONFIRM_TOKEN = "relabel"
    BATCH_SIZE = 50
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

    Result = Struct.new(
      :per_label, :sample_remote_ids, :artifact_path,
      :added_count, :skipped_count, :failed_count, :failures,
      :unmapped_required_count, :ok, keyword_init: true
    )

    def initialize(account, client: nil)
      @account = account
      @client = client
    end

    def dry_run!(artifact_dir: default_artifact_dir)
      counts, samples = scan_legacy_counts
      path = write_artifact!(artifact_dir, "dry_run", counts: counts, samples: samples)
      blank_result(counts, samples, path)
    end

    def apply!(confirm:, artifact_dir: default_artifact_dir, batch_size: BATCH_SIZE)
      raise ArgumentError, "Legacy relabel apply refused (confirm must be #{CONFIRM_TOKEN})" unless confirm.to_s == CONFIRM_TOKEN
      Carnelian::Gmail::LabelWriteGuard.refuse_modify!(account: @account, method_name: "users.messages.batchModify", reason: "Carnelian refuses name-based Gmail label writes")

      added = 0
      skipped = 0
      failures = []
      counts = Carnelian::GmailLabels::LEGACY.index_with { 0 }

      RELABEL_MAP.each do |legacy, target|
        messages = messages_with_label(legacy)
        counts[legacy] = messages.size
        next if target.nil?

        needing = messages.reject { |m| carries_label?(m, target) }
        skipped += messages.size - needing.size
        needing.each_slice(batch_size) do |batch|
          begin
            gmail.batch_add_labels(batch.map(&:remote_id), add_labels: [ target ])
            batch.each { |message| persist_add!(message, target) }
            added += batch.size
          rescue StandardError => e
            batch.each do |message|
              begin
                gmail.batch_add_labels([ message.remote_id ], add_labels: [ target ])
                persist_add!(message, target)
                added += 1
              rescue StandardError => err
                failures << { remote_id: message.remote_id, legacy: legacy, error: err.class.name, message: err.message.to_s.truncate(200) }
              end
            end
            Rails.logger.warn("[carnelian.legacy_relabel] batch failed account=#{@account.id}: #{e.class}")
          end
        end
      end
      mute_ignore_triage!

      path = write_artifact!(artifact_dir, "apply", counts: counts, samples: {},
        added_count: added, skipped_count: skipped, failed_count: failures.size, failures: failures)
      Result.new(per_label: counts, sample_remote_ids: {}, artifact_path: path,
        added_count: added, skipped_count: skipped, failed_count: failures.size, failures: failures,
        unmapped_required_count: 0, ok: failures.empty?)
    end

    # Pass when every non-nil mapping is satisfied (legacy present ⇒ mapped label present).
    def verify!(artifact_dir: default_artifact_dir)
      missing = []
      RELABEL_MAP.each do |legacy, target|
        next if target.nil?

        messages_with_label(legacy).each do |message|
          next if carries_label?(message, target)

          missing << { remote_id: message.remote_id, legacy: legacy, required: target }
        end
      end
      path = write_artifact!(artifact_dir, "verify", counts: {}, samples: {},
        failed_count: missing.size, failures: missing.first(50), unmapped_required_count: missing.size)
      Result.new(per_label: {}, sample_remote_ids: {}, artifact_path: path,
        added_count: 0, skipped_count: 0, failed_count: missing.size, failures: missing,
        unmapped_required_count: missing.size, ok: missing.empty?)
    end

    private

    def gmail
      @client ||= @account.client
    end

    def label_name_by_id
      @label_name_by_id ||= gmail.label_name_by_id.transform_keys(&:to_s).transform_values(&:to_s)
    end

    def carries_label?(message, name)
      name = name.to_s
      tokens = Array(message.remote_labels_data).map(&:to_s)
      return true if tokens.include?(name)

      tokens.any? { |token| label_name_by_id[token] == name }
    end

    def blank_result(counts, samples, path)
      Result.new(per_label: counts, sample_remote_ids: samples, artifact_path: path,
        added_count: 0, skipped_count: 0, failed_count: 0, failures: [],
        unmapped_required_count: 0, ok: true)
    end

    def scan_legacy_counts
      counts = Carnelian::GmailLabels::LEGACY.index_with { 0 }
      samples = Hash.new { |h, k| h[k] = [] }
      @account.email_messages.find_each do |message|
        RELABEL_MAP.each_key do |legacy|
          next unless carries_label?(message, legacy)

          counts[legacy] += 1
          samples[legacy] << message.remote_id if samples[legacy].size < 5
        end
      end
      [ counts, samples ]
    end

    def messages_with_label(legacy)
      rows = []
      @account.email_messages.find_each do |message|
        rows << message if carries_label?(message, legacy)
      end
      rows
    end

    def persist_add!(message, target)
      message.update!(remote_labels_data: (Array(message.remote_labels_data) + [ target ]).uniq)
      triage = message.triage_record
      return unless triage

      attrs = {}
      attrs[:category] = target if triage.category != target
      attrs[:destination] = "briefing" if target == "Digests" && triage.destination != "mute"
      triage.update!(attrs) if attrs.any?
    end

    def mute_ignore_triage!
      @account.email_messages.find_each do |message|
        next unless carries_label?(message, "Ignore")
        triage = message.triage_record
        next unless triage
        triage.update!(destination: "mute", category: nil) unless triage.destination == "mute" && triage.category.nil?
      end
    end

    def default_artifact_dir
      Pathname(ENV.fetch("CARNELIAN_ARTIFACT_DIR", Rails.root.join("tmp/carnelian-artifacts")))
    end

    def write_artifact!(artifact_dir, mode, counts:, samples:, added_count: 0, skipped_count: 0, failed_count: 0, failures: [], unmapped_required_count: 0)
      dir = Pathname(artifact_dir)
      dir.mkpath
      path = dir.join("legacy_relabel_#{mode}_account_#{@account.id}_#{Time.current.utc.strftime('%Y%m%dT%H%M%SZ')}.json")
      path.write(JSON.pretty_generate(
        mode: mode, account_id: @account.id, map: RELABEL_MAP,
        per_label_counts: counts, sample_remote_ids: samples,
        added_count: added_count, skipped_count: skipped_count,
        failed_count: failed_count, failures: failures,
        unmapped_required_count: unmapped_required_count
      ))
      path.to_s
    end
  end
end
