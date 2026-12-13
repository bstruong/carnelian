# frozen_string_literal: true

require "json"

module Carnelian
  # Dry-run INBOX restore for left_inbox=true (L3/L11). Apply is a later gated slice.
  class InboxRestoreService
    GOOGLE_SECURITY_SENDERS = %w[
      no-reply@accounts.google.com
      noreply-accounts@google.com
    ].freeze

    Result = Struct.new(
      :candidate_count, :excluded_google_security_count, :already_inbox_count,
      :sample_remote_ids, :artifact_path, keyword_init: true
    )

    def initialize(account)
      @account = account
    end

    def dry_run!(artifact_dir: default_artifact_dir)
      candidates, excluded, already = partition_records
      sample_ids = candidates.first(25).map { |r| r.email_message.remote_id }
      path = write_artifact!(
        artifact_dir: artifact_dir,
        candidate_count: candidates.size,
        excluded_google_security_count: excluded.size,
        already_inbox_count: already.size,
        sample_remote_ids: sample_ids
      )
      Result.new(
        candidate_count: candidates.size,
        excluded_google_security_count: excluded.size,
        already_inbox_count: already.size,
        sample_remote_ids: sample_ids,
        artifact_path: path
      )
    end

    private

    def partition_records
      candidates = []
      excluded = []
      already = []
      @account.triage_records.where(left_inbox: true).includes(:email_message).find_each do |record|
        message = record.email_message
        next unless message
        if google_security_sender?(message.sender)
          excluded << record
        elsif message.remote_labels_data.include?("INBOX")
          already << record
        else
          candidates << record
        end
      end
      [ candidates, excluded, already ]
    end

    def google_security_sender?(sender)
      GOOGLE_SECURITY_SENDERS.include?(SenderRule.extract_address(sender).to_s.downcase)
    end

    def default_artifact_dir
      Pathname(ENV.fetch("CARNELIAN_ARTIFACT_DIR", Rails.root.join("tmp/carnelian-artifacts")))
    end

    def write_artifact!(artifact_dir:, candidate_count:, excluded_google_security_count:, already_inbox_count:, sample_remote_ids:)
      dir = Pathname(artifact_dir)
      dir.mkpath
      path = dir.join("inbox_restore_dry_run_account_#{@account.id}_#{Time.current.utc.strftime('%Y%m%dT%H%M%SZ')}.json")
      path.write(JSON.pretty_generate(
        mode: "dry_run",
        account_id: @account.id,
        candidate_count: candidate_count,
        excluded_google_security_count: excluded_google_security_count,
        already_inbox_count: already_inbox_count,
        sample_remote_ids: sample_remote_ids
      ))
      path.to_s
    end
  end
end
