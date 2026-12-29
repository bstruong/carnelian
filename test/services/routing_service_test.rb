# frozen_string_literal: true

require "test_helper"

class RoutingServiceTest < ActiveSupport::TestCase
  setup do
    Carnelian::Gmail::Factory.reset_mock!
    @account = EmailAccount.create!(name: "Routing", email: "routing@example.com")
    Carnelian::LabelInventorySync.new(@account).sync!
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
    map_digests!
    result = @router.apply!(@message, labels: [ "Digests" ])

    assert_equal [ "Label_8" ], result[:add_labels]
    assert_empty(result[:remove_labels] & %w[INBOX UNREAD])
    assert_equal [ "INBOX", "Label_8", "UNREAD" ], @message.reload.remote_labels_data.sort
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
    assert_raises(ArgumentError) { @account.client.apply_label_ids(remote_id: @message.remote_id, add_ids: [], remove_ids: [ "INBOX" ], provenance_ids: [ "INBOX" ]) }
    assert_raises(ArgumentError) { @account.client.apply_label_ids(remote_id: @message.remote_id, add_ids: [], remove_ids: [ "UNREAD" ], provenance_ids: [ "UNREAD" ]) }
  end

  test "client rejects name-based writes and protected removals" do
    assert_raises(ArgumentError) do
      @account.client.apply_labels(remote_id: @message.remote_id, add_labels: [], remove_labels: [ "Keep" ])
    end
    assert_raises(ArgumentError) do
      @account.client.apply_labels(remote_id: @message.remote_id, add_labels: [ "Digests" ], remove_labels: [])
    end
  end

  test "first apply does not remove user-added managed labels" do
    map_interviews_and_applications!
    @message.update!(remote_labels_data: [ "INBOX", "UNREAD", "Label_4" ])

    result = @router.apply!(@message, labels: [ "Applications" ])

    assert_equal [ "Label_3" ], result[:add_labels]
    assert_empty result[:remove_labels]
    assert_includes @message.reload.remote_labels_data, "Label_4"
  end

  test "re-apply removes only previously applied Carnelian labels" do
    map_interviews_and_applications!
    @account.category_label_mappings.find_by!(internal_category: "digests").update!(gmail_label_id: "Label_8")
    @message.update!(remote_labels_data: [ "INBOX", "Label_3", "Label_4" ])
    @account.client.add_fixture(
      remote_id: @message.remote_id, thread_id: "t-route", sender: @message.sender,
      subject: @message.subject, snippet: "", body_plain: "", received_at: Time.current,
      raw_headers: {}, remote_labels: [ "INBOX", "Label_3", "Label_4" ]
    )

    result = @router.apply!(@message, labels: [ "Digests" ], previously_applied: [ "Label_3" ])

    assert_equal [ "Label_8" ], result[:add_labels]
    assert_equal [ "Label_3" ], result[:remove_labels]
    assert_includes @message.reload.remote_labels_data, "Label_4"
  end

  test "pre-v10 applied label names are not removal confirmation" do
    map_digests!
    @account.category_label_mappings.find_by!(internal_category: "applications").update!(gmail_label_id: "Label_3")
    @message.update!(remote_labels_data: [ "INBOX", "Label_8" ])

    result = @router.apply!(@message, labels: [ "Applications" ], previously_applied: [ "Digests" ])

    assert_equal [ "Label_3" ], result[:add_labels]
    assert_empty result[:remove_labels]
  end

  test "reclassify keeps a mapped label Carnelian did not newly apply" do
    map_digests!
    @account.category_label_mappings.find_by!(internal_category: "applications").update!(gmail_label_id: "Label_3")
    @message.update!(remote_labels_data: [ "INBOX", "Label_8" ])
    @account.client.add_fixture(
      remote_id: @message.remote_id, thread_id: "t-filter", sender: @message.sender,
      subject: @message.subject, snippet: "", body_plain: "", received_at: Time.current,
      raw_headers: {}, remote_labels: [ "INBOX", "Label_8" ]
    )

    first = @router.apply!(@message, labels: [ "Digests" ])
    assert_empty first[:add_labels]

    result = @router.apply!(@message, labels: [ "Applications" ], previously_applied: first[:add_labels])
    assert_equal [ "Label_3" ], result[:add_labels]
    assert_empty result[:remove_labels]
    assert_includes @message.reload.remote_labels_data, "Label_8"
  end

  test "apply removes only previously applied managed labels" do
    map_digests!
    @account.category_label_mappings.find_by!(internal_category: "security").update!(gmail_label_id: "Label_31")
    result = @router.apply!(
      @message,
      labels: [ "Digests" ],
      previously_applied: [ "Label_31", "Keep", "Employers/Acme" ]
    )

    assert_equal [ "Label_8" ], result[:add_labels]
    assert_equal [ "Label_31" ], result[:remove_labels]
  end

  test "normalizes legacy destination keys" do
    assert_equal "hold", @router.normalize_destination("later")
    assert_equal "briefing", @router.normalize_destination("news")
    assert_equal "focus", @router.normalize_destination("inbox")
  end

  test "new accounts skip Gmail labeling until a category is mapped" do
    result = @router.apply!(@message, labels: [ "Digests", "DoesNotExistFlat" ])

    assert_empty result[:add_labels]
    assert_empty @account.client.applied_labels_log
  end

  test "apply resolves renamed labels by stored gmail_label_id" do
    map_digests!
    @account.gmail_labels.find_by!(gmail_label_id: "Label_8").update!(name: "Newsletters")

    result = @router.apply!(@message, labels: [ "Digests" ])

    assert_equal [ "Label_8" ], result[:add_labels]
  end

  test "deleted mapped label is not applied or recorded" do
    map_digests!
    @account.client.listed_labels = @account.client.list_labels.reject { |row| row[:gmail_label_id] == "Label_8" }
    Carnelian::LabelInventorySync.new(@account).sync!

    result = Carnelian::RoutingService.new(@account).apply!(@message, labels: [ "Digests" ])

    assert_empty result[:add_labels]
    assert_nil @account.category_label_mappings.find_by!(internal_category: "digests").gmail_label_id
  end

  test "apply skips mapped labels under a protected prefix" do
    @account.gmail_labels.create!(gmail_label_id: "Label_keep", name: "Keep/Offers-Contracts")
    @account.category_label_mappings.find_by!(internal_category: "digests").update_columns(gmail_label_id: "Label_keep")

    result = @router.apply!(@message, labels: [ "Digests" ])

    assert_empty result[:add_labels]
  end

  private

  def map_digests!
    @account.category_label_mappings.find_by!(internal_category: "digests").update!(gmail_label_id: "Label_8")
  end

  def map_interviews_and_applications!
    @account.category_label_mappings.find_by!(internal_category: "interviews").update!(gmail_label_id: "Label_4")
    @account.category_label_mappings.find_by!(internal_category: "applications").update!(gmail_label_id: "Label_3")
  end
end
