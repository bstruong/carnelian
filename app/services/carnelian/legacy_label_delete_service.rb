# frozen_string_literal: true

require "json"

module Carnelian
  # Gated tooling for deleting the 8 legacy Carnelian labels (PR9).
  # Dry-run only reports emptiness; delete! refuses unless confirm == "DELETE_LEGACY".
  # Never call delete! without Brian's explicit approval.
  class LegacyLabelDeleteService
    ALLOWLIST = Carnelian::GmailLabels::LEGACY

    Result = Struct.new(:empty_labels, :nonempty_labels, :counts, :artifact_path, keyword_init: true)

    def initialize(account)
      @account = account
    end

    def dry_run!(artifact_dir: default_artifact_dir)
      counts = ALLOWLIST.index_with { |name| @account.email_messages.where("remote_labels LIKE ?", "%\"#{name}\"%").count }
      # Prefer in-Ruby scan for JSON array accuracy under SQLite/Postgres variance.
      counts = ALLOWLIST.index_with { 0 }
      @account.email_messages.find_each do |message|
        Array(message.remote_labels_data).each do |label|
          counts[label] += 1 if counts.key?(label)
        end
      end
      empty = counts.select { |_k, v| v.zero? }.keys
      nonempty = counts.reject { |_k, v| v.zero? }.keys
      path = write_artifact!(artifact_dir, counts, empty, nonempty)
      Result.new(empty_labels: empty, nonempty_labels: nonempty, counts: counts, artifact_path: path)
    end

    def delete!(confirm:)
      raise ArgumentError, "Legacy label delete refused (confirm must be DELETE_LEGACY)" unless confirm == "DELETE_LEGACY"
      raise "Legacy label delete is gated — refuse to run until Brian approves empty dry-run."
    end

    private

    def default_artifact_dir
      Pathname(ENV.fetch("CARNELIAN_ARTIFACT_DIR", Rails.root.join("tmp/carnelian-artifacts")))
    end

    def write_artifact!(artifact_dir, counts, empty, nonempty)
      dir = Pathname(artifact_dir)
      dir.mkpath
      path = dir.join("legacy_label_delete_dry_run_account_#{@account.id}_#{Time.current.utc.strftime('%Y%m%dT%H%M%SZ')}.json")
      path.write(JSON.pretty_generate(
        mode: "dry_run",
        account_id: @account.id,
        allowlist: ALLOWLIST,
        counts: counts,
        empty_labels: empty,
        nonempty_labels: nonempty
      ))
      path.to_s
    end
  end
end
