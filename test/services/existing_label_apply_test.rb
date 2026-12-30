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

  test "move removes previously applied ids then adds the new existing label" do
    @message.update!(remote_labels_data: [ "INBOX", "UNREAD", "Label_8" ])
    @account.client.add_fixture(remote_id: @message.remote_id, thread_id: "t-apply-1", sender: @message.sender,
      subject: @message.subject, snippet: "", body_plain: "", received_at: Time.current,
      raw_headers: {}, remote_labels: [ "INBOX", "UNREAD", "Label_8" ])

    result = @apply.move!(@message, labels: [ "Events" ], previously_applied: [ "Label_8" ])

    assert_equal [ "Label_29" ], result[:add_labels]
    assert_equal [ "Label_8" ], result[:remove_labels]
    assert_includes @message.reload.remote_labels_data, "INBOX"
    assert_not_includes @message.remote_labels_data, "Label_8"
  end
end
