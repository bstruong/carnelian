# frozen_string_literal: true

require "test_helper"

class Opportunities::AnalyzeChatsControllerTest < ActionDispatch::IntegrationTest
  setup do
    Carnelian::Inference::Factory.reset_mock!
    @account = EmailAccount.create!(name: "Opp Chat", email: "opp_chat@example.com", active: true)
    @outreach = EmailMessage.create!(
      email_account: @account,
      remote_id: "chat-recruiter",
      thread_id: "thread-chat-recruiter",
      sender: "Alex Kim <alex@clera.ai>",
      subject: "Product Engineer @ Clera — quick chat?",
      body_plain: "I'm a technical recruiter with an open Product Engineer role.",
      snippet: "Agency recruiter outreach",
      received_at: Time.utc(2026, 5, 10, 15, 0, 0)
    )
  end

  test "show renders Analyze rail with context banner" do
    get opportunity_path(@outreach.id)

    assert_response :success
    assert_select ".analyze-chat-rail"
    assert_select ".analyze-chat-rail__title", text: "Analyze"
    assert_select ".analyze-chat-rail__context", text: /Analyzing: Clera/
    assert_select "#analyze-chat-transcript .analyze-chat-bubble", minimum: 1
    assert_select "form.analyze-chat-composer"
    assert_select ".analyze-chat-engine", text: /gemma4-12b/
  end

  test "create appends turbo stream bubbles via mock inference" do
    post opportunity_analyze_chats_path(@outreach.id),
      params: { message: "Is this real recruiter outreach or a blast?" },
      as: :turbo_stream

    assert_response :success
    assert_match(/turbo-stream/, response.media_type)
    assert_match(/analyze-chat-transcript/, response.body)
    assert_match(/personalized|inbound/i, response.body)
    assert_match(/Is this real recruiter outreach/, response.body)
    assert_match(/gemma4-12b/, response.body)
  end

  test "create persists turns in SQLite keyed by account+thread" do
    assert_difference -> { AnalyzeChat.count }, 1 do
      assert_difference -> { AnalyzeMessage.count }, 2 do
        post opportunity_analyze_chats_path(@outreach.id),
          params: { message: "Is this real recruiter outreach or a blast?" },
          as: :turbo_stream
      end
    end

    assert_response :success
    chat = AnalyzeChat.find_by!(email_account_id: @account.id, thread_id: @outreach.thread_id)
    assert_equal @outreach.id.to_s, chat.opportunity_key
    assert_equal %w[user assistant], chat.analyze_messages.pluck(:role)
    assert_match(/Is this real recruiter outreach/, chat.analyze_messages.first.content)
    assert_match(/personalized|inbound/i, chat.analyze_messages.second.content)
  end

  test "create does not store analyze history in the session cookie" do
    # Seed a legacy session blob so we can assert create clears it.
    get opportunity_path(@outreach.id)
    session_before = session.to_hash

    post opportunity_analyze_chats_path(@outreach.id),
      params: { message: "Summarize fit for Circles" },
      as: :turbo_stream

    assert_response :success
    session_keys = session.to_hash.keys.map(&:to_s)
    assert session_keys.none? { |key| key.start_with?("analyze_chat:") },
      "expected no analyze_chat:* session keys, got #{session_keys.inspect}"

    # Cookie session must not grow with message content.
    session_blob = session.to_hash.to_json
    assert_no_match(/Summarize fit for Circles/, session_blob)
    assert_operator session_blob.bytesize, :<, 4_096
    assert_operator session.to_hash.size, :<=, session_before.size + 2
  end

  test "show renders persisted transcript after reload" do
    post opportunity_analyze_chats_path(@outreach.id),
      params: { message: "Is this real recruiter outreach or a blast?" },
      as: :turbo_stream
    assert_response :success

    get opportunity_path(@outreach.id)
    assert_response :success
    assert_select "#analyze-chat-transcript .analyze-chat-bubble", minimum: 3
    assert_match(/Is this real recruiter outreach/, response.body)
    assert_match(/personalized|inbound/i, response.body)
  end

  test "second turn reuses chat and includes prior history in inference" do
    post opportunity_analyze_chats_path(@outreach.id),
      params: { message: "First question about Clera" },
      as: :turbo_stream
    assert_response :success

    post opportunity_analyze_chats_path(@outreach.id),
      params: { message: "Follow up on that" },
      as: :turbo_stream
    assert_response :success

    assert_equal 1, AnalyzeChat.where(email_account_id: @account.id, thread_id: @outreach.thread_id).count
    assert_equal 4, AnalyzeMessage.joins(:analyze_chat).where(analyze_chats: { thread_id: @outreach.thread_id }).count

    last_call = Carnelian::Inference::Factory.mock_client.call_log.last
    blob = last_call[:messages].map { |m| m[:content] }.join("\n")
    assert_match(/First question about Clera/, blob)
  end


  test "analyze footer surfaces account model preset" do
    @account.update!(settings: @account.settings_data.merge("model_preset" => "gemma4-27b").to_json)

    get opportunity_path(@outreach.id)

    assert_response :success
    assert_select ".analyze-chat-engine", text: /gemma4-27b/
  end

  test "analyze falls back to the shared 12b preset when account model_preset is blank" do
    @account.update!(settings: @account.settings_data.merge("model_preset" => "").to_json)

    get opportunity_path(@outreach.id)

    assert_response :success
    assert_select ".analyze-chat-engine", text: /gemma4-12b/
    assert_equal Carnelian::DEFAULT_MODEL_PRESET, Carnelian::OpportunityAnalyzeChat::DEFAULT_MODEL
  end

  test "create with blank message returns in-rail error" do
    post opportunity_analyze_chats_path(@outreach.id),
      params: { message: "" },
      as: :turbo_stream

    assert_response :success
    assert_match(/Ask a question about this email/, response.body)
  end

  test "hidden opportunity cannot start analyze chat" do
    post opportunity_analyze_chats_path("noise-noreply-digest"),
      params: { message: "hello" },
      as: :turbo_stream

    assert_redirected_to opportunities_path
  end

  test "create sends full thread into analyze context" do
    earlier = EmailMessage.create!(
      email_account: @account,
      remote_id: "chat-recruiter-0",
      thread_id: "thread-chat-recruiter",
      sender: "Alex Kim <alex@clera.ai>",
      subject: "Product Engineer @ Clera — quick chat?",
      body_plain: "Opening thread body UNIQUE_THREAD_OPENER for Product Engineer.",
      snippet: "Opening thread",
      received_at: Time.utc(2026, 5, 9, 15, 0, 0)
    )

    post opportunity_analyze_chats_path(@outreach.id),
      params: { message: "Summarize the full thread" },
      as: :turbo_stream

    assert_response :success
    blob = Carnelian::Inference::Factory.mock_client.call_log.last[:messages].map { |m| m[:content] }.join("\n")
    assert_match(/UNIQUE_THREAD_OPENER/, blob)
    assert_match(/Thread \(oldest → newest\)/, blob)
    assert_match(/Message count: 2/, blob)
    assert_equal earlier.thread_id, @outreach.thread_id
  end
end
