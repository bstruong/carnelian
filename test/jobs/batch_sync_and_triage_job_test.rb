# frozen_string_literal: true

require "test_helper"

class BatchSyncAndTriageJobTest < ActiveJob::TestCase
  setup do
    Carnelian::Gmail::Factory.reset_mock!
    Carnelian::Inference::Factory.reset_mock!
    @account = EmailAccount.create!(name: "Job Test", email: "job_test@example.com")
  end

  test "enqueues one SyncAndTriageAccountJob per active account" do
    second = EmailAccount.create!(name: "Second", email: "second_job@example.com")

    assert_enqueued_jobs 2, only: SyncAndTriageAccountJob do
      BatchSyncAndTriageJob.perform_now(limit: 10)
    end

    assert_equal EmailAccount::SYNC_STATUS_QUEUED, @account.reload.last_sync_status
    assert_equal EmailAccount::SYNC_STATUS_QUEUED, second.reload.last_sync_status
  end

  test "no-ops with a clear log when no active accounts exist" do
    EmailAccount.destroy_all

    assert_no_enqueued_jobs only: SyncAndTriageAccountJob do
      BatchSyncAndTriageJob.perform_now(limit: 10)
    end
  end

  test "performs sync and triage on all active accounts when jobs run" do
    assert_difference -> { @account.email_messages.count }, 5 do
      assert_difference -> { @account.triage_records.count }, 5 do
        perform_enqueued_jobs only: SyncAndTriageAccountJob do
          BatchSyncAndTriageJob.perform_now(limit: 10)
        end
      end
    end

    assert_equal EmailAccount::SYNC_STATUS_OK, @account.reload.last_sync_status
  end

  test "reclassifies records created by an older ranking version" do
    perform_enqueued_jobs only: SyncAndTriageAccountJob do
      BatchSyncAndTriageJob.perform_now(limit: 10)
    end
    record = @account.triage_records.first
    record.update!(classification_version: "v2", category: "billing")
    @account.category_label_mappings.find_by!(internal_category: "digests").update!(gmail_label_id: "Label_8")

    perform_enqueued_jobs only: SyncAndTriageAccountJob do
      BatchSyncAndTriageJob.perform_now(limit: 10)
    end

    assert_equal Carnelian::TriageService::CLASSIFICATION_VERSION,
      record.reload.classification_version
    assert_not_equal "billing", record.category
  end
end
