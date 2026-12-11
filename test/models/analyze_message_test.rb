# frozen_string_literal: true

require "test_helper"

class AnalyzeMessageTest < ActiveSupport::TestCase
  setup do
    @account = EmailAccount.create!(name: "Analyze Msg", email: "analyze_msg@example.com", active: true)
    @chat = AnalyzeChat.create!(
      email_account: @account,
      thread_id: "thread-msg",
      opportunity_key: "42"
    )
  end

  test "requires valid role and content" do
    msg = @chat.analyze_messages.build(role: "user", content: "Hello")
    assert msg.valid?

    bad = @chat.analyze_messages.build(role: "system", content: "Nope")
    assert_not bad.valid?
    assert_includes bad.errors[:role], "is not included in the list"

    blank = @chat.analyze_messages.build(role: "assistant", content: "")
    assert_not blank.valid?
  end
end
