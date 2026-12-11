# frozen_string_literal: true

require "test_helper"

class EnrichmentServiceTest < ActiveSupport::TestCase
  setup do
    Carnelian::Inference::Factory.reset_mock!
    Carnelian::Notifications::NtfyService.sent_notifications = []
    Carnelian::Notifications::NtfyService.clear_inference_unreachable_alert!
    ENV["NTFY_URL"] = "http://ntfy.test/watchtower-alerts"
    @account = EmailAccount.create!(
      name: "Enrich",
      email: "enrich@example.com",
      settings: EmailAccount::DEFAULT_SETTINGS.merge("llm_enrichment_enabled" => true).to_json
    )
    @message = EmailMessage.create!(
      email_account: @account,
      remote_id: "en-1",
      sender: "a@example.com",
      subject: "Hello",
      body_plain: "CRITICAL ALERT NVMe pool"
    )
    @record = TriageRecord.create!(
      email_account: @account,
      email_message: @message,
      category: "production_alert",
      urgency: "P1",
      confidence: 0.9,
      status: TriageRecord::STATUS_AUTO_LABELED,
      destination: "focus",
      model_id: "deterministic",
      summary: "Homelab / ops alert pattern matched"
    )
  end

  teardown do
    ENV.delete("NTFY_URL")
    Carnelian::Notifications::NtfyService.clear_inference_unreachable_alert!
  end

  test "skips enrichment when offline mode is set" do
    previous = ENV["CARNELIAN_OFFLINE_MODE"]
    ENV["CARNELIAN_OFFLINE_MODE"] = "true"

    Carnelian::EnrichmentService.new(@record).enrich!
    assert_nil @record.reload.enrichment_model_id
    assert_empty Carnelian::Notifications::NtfyService.sent_notifications
  ensure
    ENV["CARNELIAN_OFFLINE_MODE"] = previous
  end

  test "skips when enrichment disabled" do
    @account.settings_data = @account.settings_data.merge("llm_enrichment_enabled" => false)
    @account.save!

    Carnelian::EnrichmentService.new(@record).enrich!
    assert_nil @record.reload.enrichment_model_id
    assert_empty Carnelian::Notifications::NtfyService.sent_notifications
  end

  test "unreachable inference logs and alerts once instead of silent skip" do
    previous_offline = ENV["CARNELIAN_OFFLINE_MODE"]
    previous_beta = ENV["BETA_OFFLINE_MODE"]
    previous_url = ENV["CARNELIAN_INFERENCE_URL"]
    ENV.delete("CARNELIAN_OFFLINE_MODE")
    ENV.delete("BETA_OFFLINE_MODE")
    ENV["CARNELIAN_INFERENCE_URL"] = "http://jarvis.jarvis.svc.cluster.local:8080/v1"

    service = Carnelian::EnrichmentService.new(@record)
    service.define_singleton_method(:prefer_mock_inference?) { false }

    original = Carnelian::Inference::Factory.method(:live_reachable?)
    Carnelian::Inference::Factory.define_singleton_method(:live_reachable?) { false }

    service.enrich!
    service.enrich!

    assert_nil @record.reload.enrichment_model_id
    assert_equal 1, Carnelian::Notifications::NtfyService.sent_notifications.size
    assert_equal "Carnelian inference unreachable",
      Carnelian::Notifications::NtfyService.sent_notifications.first[:title]
  ensure
    Carnelian::Inference::Factory.define_singleton_method(:live_reachable?, original) if original
    ENV["CARNELIAN_INFERENCE_URL"] = previous_url
    ENV["CARNELIAN_OFFLINE_MODE"] = previous_offline
    ENV["BETA_OFFLINE_MODE"] = previous_beta
  end
end
