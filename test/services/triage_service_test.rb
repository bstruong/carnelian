# frozen_string_literal: true

require "test_helper"

class TriageServiceTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    Carnelian::Gmail::Factory.reset_mock!
    Carnelian::Inference::Factory.reset_mock!
    Carnelian::Notifications::NtfyService.sent_notifications = []

    @account = EmailAccount.create!(
      name: "Triage Engine Test",
      email: "triage_svc@example.com"
    )

    @sync = Carnelian::SyncService.new(@account)
    @sync.sync!(limit: 10)
  end

  test "triages P1 infrastructure outage into pending Focus queue without calling LLM sync" do
    msg = @account.email_messages.find_by(remote_id: "msg-p1-homelab-001")
    assert_not_nil msg

    record = Carnelian::TriageService.new(msg).triage!

    assert_nil record.category
    assert_equal "P1", record.urgency
    assert_equal TriageRecord::STATUS_AUTO_LABELED, record.status
    assert_equal "focus", record.destination
    assert_equal "deterministic", record.model_id
    assert_empty record.suggested_labels_data
    assert record.rank_score >= 90

    notifications = Carnelian::Notifications::NtfyService.sent_notifications
    assert_equal 1, notifications.size
  end

  test "triages phishing threat into Suspect pending approval" do
    msg = @account.email_messages.find_by(remote_id: "msg-phishing-sec-002")
    assert_not_nil msg

    record = Carnelian::TriageService.new(msg).triage!

    assert_equal "Security", record.category
    assert_equal TriageRecord::STATUS_PENDING_APPROVAL, record.status
    assert_equal "suspect", record.destination
    assert_includes record.suggested_labels_data, "Security"
  end

  test "archives completed receipts into the Receipts collection" do
    msg = @account.email_messages.find_by(remote_id: "msg-invoice-fin-003")
    assert_not_nil msg

    record = Carnelian::TriageService.new(msg).triage!

    assert_nil record.category
    assert_equal TriageRecord::STATUS_AUTO_LABELED, record.status
    assert_equal "hold", record.destination
    assert_empty record.applied_labels_data
    assert_equal TriageRecord::QUEUE_DONE, record.queue_state
  end

  test "suppresses promotional mail even when it has list headers" do
    msg = @account.email_messages.find_by(remote_id: "msg-newsletter-promo-005")
    assert_not_nil msg

    record = Carnelian::TriageService.new(msg).triage!

    assert_nil record.category
    assert_equal "P4", record.urgency
    assert_equal TriageRecord::STATUS_AUTO_LABELED, record.status
    assert_equal "mute", record.destination
    assert_empty record.applied_labels_data

    applied_log = @account.client.applied_labels_log
    promo = applied_log.find { |l| l[:remote_id] == "msg-newsletter-promo-005" }
    assert_nil promo
  end

  test "sender training rule bypasses heuristics and routes immediately" do
    SenderRule.upsert_for!(@account, sender: "deals-promo@backlinks-booster.biz", destination: "hold")
    msg = @account.email_messages.find_by(remote_id: "msg-newsletter-promo-005")

    record = Carnelian::TriageService.new(msg).triage!

    assert_equal TriageRecord::STATUS_AUTO_LABELED, record.status
    assert_equal "hold", record.destination
    assert_equal "deterministic", record.model_id
    assert_empty record.applied_labels_data
  end

  test "skips ntfy when notify_on_p1 is disabled" do
    @account.settings_data = @account.settings_data.merge("notify_on_p1" => false)
    @account.save!
    msg = @account.email_messages.find_by(remote_id: "msg-p1-homelab-001")

    Carnelian::TriageService.new(msg).triage!

    assert_empty Carnelian::Notifications::NtfyService.sent_notifications
  end

  test "auto-routes Suspect when setting enabled" do
    @account.settings_data = @account.settings_data.merge("auto_quarantine_phishing" => true)
    @account.save!
    msg = @account.email_messages.find_by(remote_id: "msg-phishing-sec-002")

    record = Carnelian::TriageService.new(msg).triage!

    assert_equal TriageRecord::STATUS_AUTO_LABELED, record.status
    assert_equal "suspect", record.destination
    assert_empty record.applied_labels_data
  end

  test "records sender stats on triage" do
    msg = @account.email_messages.find_by(remote_id: "msg-invoice-fin-003")
    Carnelian::TriageService.new(msg).triage!

    stat = @account.sender_stats.find_by(address: "billing@acmecorp.io")
    assert_not_nil stat
    assert_operator stat.seen_count, :>=, 1
    assert_equal 0, stat.focus_count
  end

  test "auto-label does not record a Gmail label missing from the inbox" do
    @account.settings_data = @account.settings_data.merge("auto_quarantine_phishing" => true)
    @account.save!
    @account.client.available_labels = @account.client.get_labels - [ "Security" ]
    msg = @account.email_messages.find_by(remote_id: "msg-phishing-sec-002")

    record = Carnelian::TriageService.new(msg).triage!

    assert_equal "suspect", record.destination
    assert_empty record.applied_labels_data
    assert_not_includes msg.reload.remote_labels_data, "Security"
  end

  test "triage stores classification version v10 and keeps one record per message" do
    assert_equal "v10", Carnelian::TriageService::CLASSIFICATION_VERSION
    msg = @account.email_messages.find_by(remote_id: "msg-invoice-fin-003")

    first = Carnelian::TriageService.new(msg).triage!
    second = Carnelian::TriageService.new(msg.reload).triage!

    assert_equal "v10", first.classification_version
    assert_equal first.id, second.id
    assert_equal 1, TriageRecord.where(email_message_id: msg.id).count
  end

  test "direct triage leaves stale unmapped records unchanged" do
    msg = @account.email_messages.find_by(remote_id: "msg-invoice-fin-003")
    record = Carnelian::TriageService.new(msg).triage!
    record.update!(classification_version: "v9", applied_labels_data: [ "Label_3" ])

    returned = Carnelian::TriageService.new(msg.reload).triage!

    assert_equal record.id, returned.id
    assert_equal "v9", returned.classification_version
    assert_equal [ "Label_3" ], returned.applied_labels_data
  end

  test "retriage keeps existing enrichment summary risk and action items" do
    map_digests!
    msg = @account.email_messages.find_by(remote_id: "msg-invoice-fin-003")
    record = Carnelian::TriageService.new(msg).triage!
    record.update!(
      classification_version: "v9",
      summary: "LLM summary stays",
      risk_indicators_data: [ "budget risk" ],
      action_items_data: [ { "task" => "Reply" } ],
      enrichment_model_id: "gemma4-4b"
    )

    again = Carnelian::TriageService.new(msg.reload).triage!

    assert_equal "LLM summary stays", again.summary
    assert_equal [ "budget risk" ], again.risk_indicators_data
    assert_equal [ { "task" => "Reply" } ], again.action_items_data
    assert_equal "gemma4-4b", again.enrichment_model_id
  end

  test "retriage skips enrichment enqueue when enrichment summary already exists" do
    with_enrichment_enqueue do
      map_digests!
      msg = @account.email_messages.find_by(remote_id: "msg-invoice-fin-003")
      record = Carnelian::TriageService.new(msg).triage!
      record.update!(classification_version: "v9", enrichment_model_id: "gemma4-4b", summary: "Kept")

      assert_no_enqueued_jobs only: EnrichTriageJob do
        Carnelian::TriageService.new(msg.reload).triage!
      end
    end
  end

  test "first triage keeps filter Digests and unmapped Recruiters" do
    map_developer_labels!
    @account.client.label_name_by_id = @account.client.label_name_by_id.merge("Label_2" => "UnmappedTwo")
    Carnelian::LabelInventorySync.new(@account).sync!
    msg = EmailMessage.create!(
      email_account: @account,
      remote_id: "sf-ruby-filter-1",
      sender: "news@sfruby.example",
      subject: "SF Ruby weekly",
      body_plain: "This week in Ruby.",
      raw_headers_data: { "List-Unsubscribe" => "<mailto:u@example.com>" },
      remote_labels_data: [ "INBOX", "UNREAD", "Label_8", "Label_1", "Label_2" ]
    )
    @account.client.add_fixture(
      remote_id: msg.remote_id, thread_id: "thread-sf-1", sender: msg.sender, subject: msg.subject,
      snippet: msg.subject, body_plain: msg.body_plain, received_at: Time.current, raw_headers: {},
      remote_labels: [ "INBOX", "UNREAD", "Label_8", "Label_1", "Label_2" ]
    )

    Carnelian::TriageService.new(msg).triage!

    remote = msg.reload.remote_labels_data
    assert_includes remote, "Label_8"
    assert_includes remote, "Label_1"
    assert_includes remote, "Label_2"
    assert_empty Array(@account.client.applied_labels_log.last&.dig(:remove_labels))
  end

  test "greenhouse application keeps filter-applied Interviews label" do
    map_interviews_and_applications!
    msg = EmailMessage.create!(
      email_account: @account,
      remote_id: "gh-interview-filter-1",
      sender: "noreply@greenhouse.io",
      subject: "Interview invitation: schedule your interview",
      snippet: "Please confirm your interview slot",
      body_plain: "Thanks for applying. Please schedule your interview.",
      remote_labels_data: [ "INBOX", "UNREAD", "Label_4" ]
    )
    @account.client.add_fixture(
      remote_id: msg.remote_id,
      thread_id: "thread-gh-1",
      sender: msg.sender,
      subject: msg.subject,
      snippet: msg.snippet,
      body_plain: msg.body_plain,
      received_at: Time.current,
      raw_headers: {},
      remote_labels: [ "INBOX", "UNREAD", "Label_4" ]
    )

    record = Carnelian::TriageService.new(msg).triage!

    assert_equal "Applications", record.category
    assert_includes record.applied_labels_data, "Label_3"
    assert_includes msg.reload.remote_labels_data, "Label_4"
    log = @account.client.applied_labels_log.last
    assert_empty Array(log && log[:remove_labels])
  end

  test "retriage enqueues enrichment when record lacks enrichment summary" do
    with_enrichment_enqueue do
      map_digests!
      msg = @account.email_messages.find_by(remote_id: "msg-invoice-fin-003")
      record = Carnelian::TriageService.new(msg).triage!
      record.update!(classification_version: "v9", enrichment_model_id: nil)

      assert_enqueued_with(job: EnrichTriageJob, args: [ record.id ]) do
        Carnelian::TriageService.new(msg.reload).triage!
      end
    end
  end

  private

  def map_digests!
    @account.category_label_mappings.find_by!(internal_category: "digests").update!(gmail_label_id: "Label_8")
  end

  def map_interviews_and_applications!
    @account.category_label_mappings.find_by!(internal_category: "interviews").update!(gmail_label_id: "Label_4")
    @account.category_label_mappings.find_by!(internal_category: "applications").update!(gmail_label_id: "Label_3")
  end

  def map_developer_labels!
    map_digests!
    map_interviews_and_applications!
    @account.category_label_mappings.find_by!(internal_category: "events").update!(gmail_label_id: "Label_29")
    @account.category_label_mappings.find_by!(internal_category: "security").update!(gmail_label_id: "Label_31")
  end

  def with_enrichment_enqueue
    previous = ENV["CARNELIAN_OFFLINE_MODE"]
    ENV.delete("CARNELIAN_OFFLINE_MODE")
    yield
  ensure
    ENV["CARNELIAN_OFFLINE_MODE"] = previous
  end
end
