# frozen_string_literal: true

require "test_helper"

class ExistingLabelApplyTest < ActiveSupport::TestCase
  setup do
    Carnelian::Gmail::Factory.reset_mock!
    @account = EmailAccount.create!(name: "Apply Existing", email: "apply-existing@example.com")
    Carnelian::LabelInventorySync.new(@account).sync!
    @message = EmailMessage.create!(
      email_account: @account, remote_id: "apply-1", sender: "a@example.com",
      subject: "Hello", remote_labels_data: [ "INBOX", "UNREAD" ]
    )
    @account.client.add_fixture(
      remote_id: @message.remote_id, thread_id: "t-apply-1", sender: @message.sender,
      subject: @message.subject, snippet: "", body_plain: "", received_at: Time.current,
      raw_headers: {}, remote_labels: [ "INBOX", "UNREAD" ]
    )
    @apply = Carnelian::ExistingLabelApply.new(@account)
  end

  test "adds an existing user label and leaves INBOX in place" do
    result = @apply.apply!(@message, labels: [ "Events" ])

    assert_equal [ "Label_29" ], result[:add_labels]
    assert_includes @message.reload.remote_labels_data, "INBOX"
    assert_includes @message.remote_labels_data, "Label_29"
  end

  test "skips names that are not existing labels on the account" do
    result = @apply.apply!(@message, labels: [ "Brand New Label" ])

    assert_empty result[:add_labels]
    assert_empty @account.client.applied_labels_log
  end
end
