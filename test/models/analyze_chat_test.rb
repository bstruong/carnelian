# frozen_string_literal: true

require "test_helper"

class AnalyzeChatTest < ActiveSupport::TestCase
  setup do
    @account = EmailAccount.create!(name: "Analyze Chat", email: "analyze_chat_model@example.com", active: true)
    @message = EmailMessage.create!(
      email_account: @account,
      remote_id: "analyze-chat-model-1",
      thread_id: "thread-analyze-chat-model",
      sender: "Alex Kim <alex@clera.ai>",
      subject: "Product Engineer @ Clera",
      body_plain: "Open role",
      snippet: "Open role",
      received_at: Time.utc(2026, 5, 10, 15, 0, 0)
    )
    @opportunity = Carnelian::OpportunityCatalog::Opportunity.new(
      id: @message.id.to_s,
      email_message_id: @message.id,
      email_account_id: @account.id,
      company: "Clera",
      role: "Product Engineer",
      from_name: "Alex Kim",
      from_email: "alex@clera.ai",
      kind: "recruiter",
      signal: "high",
      subject: @message.subject,
      snippet: @message.snippet,
      mailbox_email: @account.email,
      received_label: "1d ago",
      reasons: [ "Known recruiter pattern" ],
      needs_confirm: false,
      contract_version: Carnelian::OpportunityCatalog::CONTRACT_VERSION,
      provider_thread_id: @message.thread_id,
      provider_message_ids: [ @message.remote_id ],
      received_at: @message.received_at
    )
  end

  test "for_opportunity! creates one chat per account+thread" do
    first = AnalyzeChat.for_opportunity!(@opportunity)
    second = AnalyzeChat.for_opportunity!(@opportunity)

    assert_equal first.id, second.id
    assert_equal @account.id, first.email_account_id
    assert_equal "thread-analyze-chat-model", first.thread_id
    assert_equal @message.id.to_s, first.opportunity_key
    assert_equal 1, AnalyzeChat.where(email_account_id: @account.id, thread_id: first.thread_id).count
  end

  test "append_turn! persists user and assistant messages" do
    chat = AnalyzeChat.for_opportunity!(@opportunity)
    chat.append_turn!(user_content: "Is this real?", assistant_content: "Looks personalized.")

    assert_equal 2, chat.analyze_messages.count
    assert_equal %w[user assistant], chat.analyze_messages.pluck(:role)
    assert_equal [ "Is this real?", "Looks personalized." ], chat.analyze_messages.pluck(:content)
  end

  test "history_for_inference returns capped role/content hashes" do
    chat = AnalyzeChat.for_opportunity!(@opportunity)
    8.times do |i|
      chat.append_turn!(user_content: "q#{i}", assistant_content: "a#{i}")
    end

    history = chat.history_for_inference(limit: 4)
    assert_equal 4, history.size
    assert_equal({ role: "user", content: "q6" }, history[0])
    assert_equal({ role: "assistant", content: "a7" }, history[3])
  end
end
