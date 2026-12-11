# frozen_string_literal: true

require "test_helper"

class RoutingServiceTest < ActiveSupport::TestCase
  setup do
    Carnelian::Gmail::Factory.reset_mock!
    @account = EmailAccount.create!(name: "Routing", email: "routing@example.com")
    @message = EmailMessage.create!(
      email_account: @account,
      remote_id: "route-1",
      sender: "news@example.com",
      subject: "Hello",
      remote_labels_data: [ "INBOX", "UNREAD" ]
    )
    @router = Carnelian::RoutingService.new(@account)
  end

  test "apply removes INBOX when leave_inbox is true" do
    result = @router.apply!(@message, labels: [ "Briefing" ], leave_inbox: true)

    assert_equal [ "Briefing" ], result[:add_labels]
    assert_includes result[:remove_labels], "INBOX"
    assert_not_includes result[:remove_labels], "Briefing"
    assert_equal [ "Briefing", "UNREAD" ], @message.reload.remote_labels_data.sort

    log = @account.client.applied_labels_log.last
    assert_includes log[:remove_labels], "INBOX"
  end

  test "destination_for maps briefing phishing hold and focus" do
    assert_equal "briefing", @router.destination_for(category: "newsletter", urgency: "P4")
    assert_equal "suspect", @router.destination_for(category: "phishing_threat", urgency: "P1")
    assert_equal "hold", @router.destination_for(category: "general", urgency: "P4")
    assert_equal "focus", @router.destination_for(category: "production_alert", urgency: "P1")
  end

  test "leave_inbox_for honors auto_archive_p4" do
    @account.settings_data = @account.settings_data.merge("auto_archive_p4" => true)
    @account.save!

    assert @router.leave_inbox_for?(category: "newsletter", urgency: "P4", destination: "briefing")

    @account.settings_data = @account.settings_data.merge("auto_archive_p4" => false)
    @account.save!
    router = Carnelian::RoutingService.new(@account.reload)

    assert_not router.leave_inbox_for?(category: "newsletter", urgency: "P4", destination: "briefing")
  end

  test "leave_inbox_for honors auto_quarantine_phishing for suspect" do
    @account.settings_data = @account.settings_data.merge("auto_quarantine_phishing" => true)
    @account.save!
    router = Carnelian::RoutingService.new(@account.reload)

    assert router.leave_inbox_for?(category: "phishing_threat", urgency: "P2", destination: "suspect")
  end

  test "normalizes legacy destination keys" do
    assert_equal "hold", @router.normalize_destination("later")
    assert_equal "briefing", @router.normalize_destination("news")
    assert_equal "focus", @router.normalize_destination("inbox")
  end
end
