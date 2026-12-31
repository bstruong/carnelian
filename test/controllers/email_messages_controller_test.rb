# frozen_string_literal: true

require "test_helper"

class EmailMessagesControllerTest < ActionDispatch::IntegrationTest
  setup do
    Carnelian::Gmail::Factory.reset_mock!
    @account = EmailAccount.create!(name: "Detail", email: "detail@example.com")
    @message = EmailMessage.create!(
      email_account: @account, remote_id: "det-1", sender: "news@example.com",
      subject: "SYNTHETIC detail", body_plain: "plain only", received_at: Time.current
    )
  end

  def test_show_hydrates_missing_html_without_writing_gmail
    @account.client.add_fixture(
      remote_id: "det-1", body_plain: "plain only", body_html: "<p>Hydrated body</p>"
    )

    get email_message_path(@message)

    assert_response :success
    assert_equal "<p>Hydrated body</p>", @message.reload.body_html
    assert_empty @account.client.applied_labels_log
  end
end
