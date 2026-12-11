# frozen_string_literal: true

require "test_helper"

class GmailBackfillServiceTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    Carnelian::Gmail::Factory.reset_mock!
    Carnelian::Inference::Factory.reset_mock!
    @account = EmailAccount.create!(
      name: "Backfill Test",
      email: "backfill_test@example.com",
      sync_cursor: "history-keep-me"
    )
  end

  teardown do
    Carnelian::Gmail::Factory.reset_mock!
    Carnelian::Inference::Factory.reset_mock!
  end

  test "gmail_query uses inclusive end date via exclusive before:" do
    query = Carnelian::GmailBackfillService.gmail_query(
      start_on: Date.new(2026, 9, 1),
      end_on: Date.new(2026, 9, 30)
    )
    assert_equal "after:2026/09/01 before:2026/10/01", query
  end

  test "gmail_query omits before when end_on blank" do
    query = Carnelian::GmailBackfillService.gmail_query(start_on: "2026-09-01")
    assert_equal "after:2026/09/01", query
  end

  test "pages messages, triages, dedupes, and preserves sync_cursor" do
    backfill = GmailBackfill.create!(
      email_account: @account,
      start_on: 90.days.ago.to_date,
      status: GmailBackfill::STATUS_QUEUED
    )

    assert_difference -> { @account.email_messages.count }, 5 do
      assert_difference -> { @account.triage_records.count }, 5 do
        result = Carnelian::GmailBackfillService.new(backfill).run_pages!(max_pages: 10)
        assert_equal :done, result
      end
    end

    backfill.reload
    assert_equal GmailBackfill::STATUS_COMPLETED, backfill.status
    assert_equal 5, backfill.fetched_count
    assert_equal 5, backfill.new_count
    assert_equal 0, backfill.skipped_count
    assert_equal 5, backfill.triaged_count
    assert_nil backfill.page_token
    assert_equal "history-keep-me", @account.reload.sync_cursor

    second = GmailBackfill.create!(
      email_account: @account,
      start_on: 90.days.ago.to_date,
      status: GmailBackfill::STATUS_QUEUED
    )
    assert_no_difference -> { @account.email_messages.count } do
      Carnelian::GmailBackfillService.new(second).run_pages!(max_pages: 10)
    end
    second.reload
    assert_equal 5, second.fetched_count
    assert_equal 0, second.new_count
    assert_equal 5, second.skipped_count
  end

  test "enqueue creates records and jobs" do
    assert_enqueued_with(job: GmailBackfillJob) do
      created = Carnelian::GmailBackfillService.enqueue!(
        accounts: [ @account ],
        start_on: Date.new(2026, 9, 1),
        end_on: Date.new(2026, 9, 15)
      )
      assert_equal 1, created.size
      assert_equal Date.new(2026, 9, 1), created.first.start_on
      assert_equal Date.new(2026, 9, 15), created.first.end_on
    end
  end

  test "run_pages resumes via page_token and never assigns sync_cursor" do
    client = Carnelian::Gmail::Factory.for(@account)
    12.times do |i|
      client.add_fixture(
        remote_id: "msg-page-#{i}",
        thread_id: "thread-page-#{i}",
        sender: "recruiter#{i}@example.com",
        recipient: @account.email,
        subject: "Role #{i}",
        snippet: "Opportunity #{i}",
        body_plain: "Hello about role #{i}",
        body_html: "<p>Hello about role #{i}</p>",
        received_at: (i + 1).hours.ago,
        raw_headers: { "From" => "recruiter#{i}@example.com" },
        remote_labels: [ "INBOX" ]
      )
    end

    stub_const = Carnelian::GmailBackfillService
    previous = stub_const::BATCH_SIZE
    stub_const.send(:remove_const, :BATCH_SIZE)
    stub_const.const_set(:BATCH_SIZE, 3)

    backfill = GmailBackfill.create!(
      email_account: @account,
      start_on: 90.days.ago.to_date,
      status: GmailBackfill::STATUS_QUEUED
    )

    begin
      first = Carnelian::GmailBackfillService.new(backfill).run_pages!(max_pages: 1)
      assert_equal :continue, first
      backfill.reload
      assert_equal GmailBackfill::STATUS_RUNNING, backfill.status
      assert_equal "3", backfill.page_token
      assert_equal 3, backfill.fetched_count
      assert_equal "history-keep-me", @account.reload.sync_cursor

      second = Carnelian::GmailBackfillService.new(backfill).run_pages!(max_pages: 20)
      assert_equal :done, second
      backfill.reload
      assert_equal GmailBackfill::STATUS_COMPLETED, backfill.status
      assert_nil backfill.page_token
      assert_operator backfill.fetched_count, :>=, 12
      assert_equal "history-keep-me", @account.reload.sync_cursor
    ensure
      stub_const.send(:remove_const, :BATCH_SIZE)
      stub_const.const_set(:BATCH_SIZE, previous)
    end
  end

  test "expire_stale clears abandoned in-progress rows" do
    stale = GmailBackfill.create!(
      email_account: @account,
      start_on: Date.new(2026, 8, 1),
      status: GmailBackfill::STATUS_RUNNING,
      started_at: 3.hours.ago
    )
    stale.update_columns(updated_at: 3.hours.ago, started_at: 3.hours.ago)
    GmailBackfill.expire_stale!(older_than: 2.hours)
    assert_equal GmailBackfill::STATUS_FAILED, stale.reload.status
    assert_match(/timed out/i, stale.last_error)
  end
end
