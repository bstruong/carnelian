# frozen_string_literal: true

require "json"

module Carnelian
  # Delete the 8 legacy Carnelian Gmail labels (PR9).
  # Refuses unless verify! passes and confirm == DELETE_LEGACY.
  # Never deletes messages; never removes INBOX/UNREAD; never touches the six flats
  # or Employers/Keep protecteds.
  class LegacyLabelDeleteService
    ALLOWLIST = Carnelian::GmailLabels::LEGACY
    FORBIDDEN = (
      Carnelian::GmailLabels::CATEGORIES +
      %w[INBOX UNREAD Employers Keep] +
      [ "Keep/Offers-Contracts" ]
    ).freeze
    CONFIRM_TOKEN = "DELETE_LEGACY"

    Result = Struct.new(
      :empty_labels, :nonempty_labels, :counts, :artifact_path,
      :deleted, :failed, :failures, :ok, keyword_init: true
    )

    def initialize(account, client: nil)
      @account = account
      @client = client
    end

    def dry_run!(artifact_dir: default_artifact_dir)
      counts = scan_counts
      empty = counts.select { |_k, v| v.zero? }.keys
      nonempty = counts.reject { |_k, v| v.zero? }.keys
      path = write_artifact!(artifact_dir, "dry_run", counts: counts, empty: empty, nonempty: nonempty)
      Result.new(empty_labels: empty, nonempty_labels: nonempty, counts: counts, artifact_path: path,
        deleted: [], failed: [], failures: [], ok: true)
    end

    def delete!(confirm:, artifact_dir: default_artifact_dir, require_verify: true)
      raise ArgumentError, "Legacy label delete refused (confirm must be #{CONFIRM_TOKEN})" unless confirm.to_s == CONFIRM_TOKEN
      Carnelian::Gmail::LabelWriteGuard.refuse!(account: @account, method_name: "users.labels.delete")

      if require_verify
        verify = Carnelian::LegacyRelabelService.new(@account, client: gmail).verify!(artifact_dir: artifact_dir)
        raise "Legacy label delete refused — relabel verify failed (unmapped_required=#{verify.unmapped_required_count})" unless verify.ok
      end

      deleted = []
      failures = []
      ALLOWLIST.each do |name|
        raise ArgumentError, "refusing forbidden label delete: #{name}" if FORBIDDEN.include?(name) || Carnelian::GmailLabels.protected_name?(name)

        begin
          gmail.delete_label_by_name!(name)
          deleted << name
          strip_local_label!(name)
        rescue StandardError => e
          failures << { label: name, error: e.class.name, message: e.message.to_s.truncate(200) }
        end
      end

      counts = scan_counts
      path = write_artifact!(
        artifact_dir, "apply", counts: counts,
        empty: counts.select { |_k, v| v.zero? }.keys,
        nonempty: counts.reject { |_k, v| v.zero? }.keys,
        deleted: deleted, failures: failures
      )
      Result.new(
        empty_labels: counts.select { |_k, v| v.zero? }.keys,
        nonempty_labels: counts.reject { |_k, v| v.zero? }.keys,
        counts: counts, artifact_path: path,
        deleted: deleted, failed: failures.map { |f| f[:label] }, failures: failures,
        ok: failures.empty?
      )
    end

    private

    def gmail
      @client ||= @account.client
    end

    def label_name_by_id
      @label_name_by_id ||= gmail.label_name_by_id.transform_keys(&:to_s).transform_values(&:to_s)
    end

    def tokens_matching(name)
      name = name.to_s
      ids = label_name_by_id.select { |_id, n| n == name }.keys
      [ name, *ids ]
    end

    def carries_label?(message, name)
      tokens = Array(message.remote_labels_data).map(&:to_s)
      tokens_matching(name).any? { |token| tokens.include?(token) }
    end

    def scan_counts
      counts = ALLOWLIST.index_with { 0 }
      @account.email_messages.find_each do |message|
        ALLOWLIST.each do |name|
          counts[name] += 1 if carries_label?(message, name)
        end
      end
      counts
    end

    def strip_local_label!(name)
      drop = tokens_matching(name)
      @account.email_messages.find_each do |message|
        labels = Array(message.remote_labels_data).map(&:to_s)
        next unless drop.any? { |token| labels.include?(token) }

        message.update!(remote_labels_data: labels - drop)
      end
    end

    def default_artifact_dir
      Pathname(ENV.fetch("CARNELIAN_ARTIFACT_DIR", Rails.root.join("tmp/carnelian-artifacts")))
    end

    def write_artifact!(artifact_dir, mode, counts:, empty:, nonempty:, deleted: [], failures: [])
      dir = Pathname(artifact_dir)
      dir.mkpath
      path = dir.join("legacy_label_delete_#{mode}_account_#{@account.id}_#{Time.current.utc.strftime('%Y%m%dT%H%M%SZ')}.json")
      path.write(JSON.pretty_generate(
        mode: mode, account_id: @account.id, allowlist: ALLOWLIST,
        counts: counts, empty_labels: empty, nonempty_labels: nonempty,
        deleted: deleted, failures: failures
      ))
      path.to_s
    end
  end
end
