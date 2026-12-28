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

  test "apply never removes INBOX or UNREAD" do
    result = @router.apply!(@message, labels: [ "Digests" ])

    assert_equal [ "Digests" ], result[:add_labels]
    assert_empty(result[:remove_labels] & %w[INBOX UNREAD])
    assert_not_includes result[:remove_labels], "Digests"
    assert_equal [ "Digests", "INBOX", "UNREAD" ], @message.reload.remote_labels_data.sort

    log = @account.client.applied_labels_log.last
    assert_empty(log[:remove_labels] & %w[INBOX UNREAD])
  end

  test "destination_for maps briefing phishing hold and focus" do
    assert_equal "briefing", @router.destination_for(category: "newsletter", urgency: "P4")
    assert_equal "suspect", @router.destination_for(category: "phishing_threat", urgency: "P1")
    assert_equal "hold", @router.destination_for(category: "general", urgency: "P4")
    assert_equal "focus", @router.destination_for(category: "production_alert", urgency: "P1")
  end

  test "labels_for_destination emits six-flat names and mute applies none" do
    assert_equal [ "Digests" ], @router.labels_for_destination("briefing", suggested: [ "Briefing" ])
    assert_equal [ "Security" ], @router.labels_for_destination("suspect", suggested: [ "Suspect" ])
    assert_empty @router.labels_for_destination("mute", suggested: [ "Ignore" ])
    assert_empty @router.labels_for_destination("focus", suggested: [ "Focus", "People" ])
    assert_equal [ "Interviews" ], @router.labels_for_destination("focus", suggested: [ "Interviews" ])
    assert_equal [ "Events" ], @router.labels_for_destination("hold", suggested: [ "Events" ])
  end

  test "client rejects INBOX or UNREAD removals" do
    assert_raises(ArgumentError) { @account.client.apply_labels(remote_id: @message.remote_id, add_labels: [], remove_labels: [ "INBOX" ]) }
    assert_raises(ArgumentError) { @account.client.apply_labels(remote_id: @message.remote_id, add_labels: [], remove_labels: [ "UNREAD" ]) }
  end

  test "client rejects protected label removals and soft-fails missing names" do
    assert_raises(ArgumentError) do
      @account.client.apply_labels(remote_id: @message.remote_id, add_labels: [], remove_labels: [ "Keep" ])
    end

    @account.client.apply_labels(
      remote_id: @message.remote_id,
      add_labels: [ "Digests", "DoesNotExistFlat" ],
      remove_labels: []
    )
    log = @account.client.applied_labels_log.last
    assert_equal [ "Digests" ], log[:add_labels]
    assert_includes @account.client.missing_labels, "DoesNotExistFlat"
  end

  test "apply removes only previously applied managed labels" do
    result = @router.apply!(
      @message,
      labels: [ "Digests" ],
      previously_applied: [ "Briefing", "Keep", "Employers/Acme" ]
    )

    assert_equal [ "Digests" ], result[:add_labels]
    assert_equal [ "Briefing" ], result[:remove_labels]
  end

  test "normalizes legacy destination keys" do
    assert_equal "hold", @router.normalize_destination("later")
    assert_equal "briefing", @router.normalize_destination("news")
    assert_equal "focus", @router.normalize_destination("inbox")
  end

  test "apply records only labels that exist in the account" do
    @account.client.available_labels = @account.client.get_labels - [ "Digests" ]
    @router = Carnelian::RoutingService.new(@account)

    result = @router.apply!(@message, labels: [ "Digests", "Security" ])

    assert_equal [ "Security" ], result[:add_labels]
    assert_not_includes @message.reload.remote_labels_data, "Digests"
    assert_includes @message.remote_labels_data, "Security"
    log = @account.client.applied_labels_log.last
    assert_equal [ "Security" ], log[:add_labels]
  end

  test "apply does not record a missing label as applied" do
    @account.client.available_labels = %w[INBOX UNREAD Security]
    @router = Carnelian::RoutingService.new(@account)

    result = @router.apply!(@message, labels: [ "DoesNotExistFlat" ])

    assert_empty result[:add_labels]
    assert_not_includes @message.reload.remote_labels_data, "DoesNotExistFlat"
  end
end
