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

  def test_show_renders_sanitized_html_in_a_sandboxed_iframe
    @message.update!(body_html: %(<p>Hello</p><script>alert(1)</script><img src="https://tracker.example/pixel.gif">))

    get email_message_path(@message)

    assert_response :success
    assert_select "iframe.message-html[sandbox]"
    assert_select "a", text: "Show images", count: 0
    assert_match(/Hello/, response.body)
    assert_match(%r{/email_images/proxy\?token=}, response.body)
    assert_match(/img-src &#39;self&#39; data:/, response.body)
    assert_no_match(/&lt;script/i, response.body)
    assert_no_match(%r{https://tracker\.example/pixel\.gif}, response.body)
  end

  def test_show_plain_text_shortens_long_urls
    @message.update!(body_html: nil, body_plain: "View https://www.example.com/comm/redirect/?token=abcdefghijklmnopqrstuvwxyz012345")

    get email_message_path(@message)

    assert_response :success
    assert_select ".message-plain a", text: "www.example.com"
    assert_select "iframe.message-html", count: 0
  end
end
