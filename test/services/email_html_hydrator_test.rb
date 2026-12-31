# frozen_string_literal: true

require "test_helper"

class EmailHtmlHydratorTest < ActiveSupport::TestCase
  setup do
    Carnelian::Gmail::Factory.reset_mock!
    @account = EmailAccount.create!(name: "Hydrate", email: "hydrate@example.com")
    @message = EmailMessage.create!(
      email_account: @account, remote_id: "hyd-1", sender: "news@example.com",
      subject: "SYNTHETIC html", body_plain: "plain only", received_at: Time.current
    )
  end

  def test_fetches_and_stores_html_when_the_column_is_nil
    @account.client.add_fixture(
      remote_id: "hyd-1", body_plain: "plain only",
      body_html: "<p>Hello from <a href=\"https://example.com\">example</a></p>"
    )

    Carnelian::EmailHtmlHydrator.call(@message)

    assert_includes @message.reload.body_html, "Hello from"
    assert_empty @account.client.applied_labels_log
  end

  def test_does_not_refetch_when_html_was_already_stored
    @message.update!(body_html: "<p>Cached</p>")
    @account.client.add_fixture(remote_id: "hyd-1", body_html: "<p>Remote</p>")

    Carnelian::EmailHtmlHydrator.call(@message)

    assert_equal "<p>Cached</p>", @message.reload.body_html
  end
end
