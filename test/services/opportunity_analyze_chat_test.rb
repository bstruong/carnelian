# frozen_string_literal: true

require "test_helper"

class OpportunityAnalyzeChatTest < ActiveSupport::TestCase
  setup do
    Carnelian::Inference::Factory.reset_mock!
    @account = EmailAccount.create!(name: "Analyze", email: "analyze@example.com", active: true)
    @message = EmailMessage.create!(
      email_account: @account,
      remote_id: "analyze-1",
      thread_id: "thread-analyze-1",
      sender: "Alex Kim <alex@clera.ai>",
      subject: "Product Engineer @ Clera — quick chat?",
      body_plain: "I'm a technical recruiter with an open Product Engineer role at Clera. Would love a quick chat.",
      snippet: "Agency recruiter outreach",
      received_at: Time.utc(2026, 5, 10, 15, 0, 0)
    )
    @opportunity = Carnelian::OpportunityCatalog::Opportunity.new(
      id: @message.id.to_s,
      email_message_id: @message.id,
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

  test "returns mock assistant reply with current-email context only" do
    result = Carnelian::OpportunityAnalyzeChat.new(
      opportunity: @opportunity,
      email_message: @message
    ).call("Is this real recruiter outreach or a blast?")

    assert_nil result.error
    assert_match(/personalized|inbound/i, result.assistant_message)
    assert_match(/Clera/, result.assistant_message)

    log = Carnelian::Inference::Factory.mock_client.call_log.last
    blob = log[:messages].map { |m| m[:content] }.join("\n")
    assert_match(/Clera/, blob)
    assert_match(/Product Engineer/, blob)
    assert_match(/body:/i, blob)
    refute_match(/other mailbox dump/i, blob)
    assert_equal false, log[:json_mode]
  end

  test "includes triage summary when present" do
    TriageRecord.create!(
      email_account: @account,
      email_message: @message,
      category: "actionable",
      urgency: "P3",
      confidence: 0.8,
      action_required: false,
      status: TriageRecord::STATUS_PENDING_APPROVAL,
      destination: "focus",
      queue_state: TriageRecord::QUEUE_OPEN,
      summary: "Recruiter pitch for Product Engineer"
    )

    Carnelian::OpportunityAnalyzeChat.new(
      opportunity: @opportunity,
      email_message: @message.reload
    ).call("Summarize the ask")

    blob = Carnelian::Inference::Factory.mock_client.call_log.last[:messages].map { |m| m[:content] }.join("\n")
    assert_match(/Watchtower summary: Recruiter pitch/, blob)
  end

  test "blank message returns validation error without calling inference" do
    Carnelian::Inference::Factory.reset_mock!
    result = Carnelian::OpportunityAnalyzeChat.new(
      opportunity: @opportunity,
      email_message: @message
    ).call("   ")

    assert_equal "Ask a question about this email.", result.error
    assert_empty Carnelian::Inference::Factory.mock_client.call_log
  end

  test "propagates client failures as graceful rail errors" do
    boom = Object.new
    def boom.chat_completion(**)
      raise Errno::ECONNREFUSED, "Connection refused"
    end

    result = Carnelian::OpportunityAnalyzeChat.new(
      opportunity: @opportunity,
      email_message: @message,
      client: boom
    ).call("What is the role?")

    assert_match(/unreachable/i, result.error)
    assert_nil result.assistant_message
  end

  test "refuses silent MockClient when live inference is unreachable" do
    Carnelian::Inference::Factory.reset_mock!
    chat = Carnelian::OpportunityAnalyzeChat.new(
      opportunity: @opportunity,
      email_message: @message
    )
    chat.define_singleton_method(:prefer_mock_inference?) { false }

    original = Carnelian::Inference::Factory.method(:live_reachable?)
    Carnelian::Inference::Factory.define_singleton_method(:live_reachable?) { false }
    begin
      result = chat.call("Summarize this email thread")

      assert_match(/unreachable/i, result.error)
      assert_nil result.assistant_message
      assert_empty Carnelian::Inference::Factory.mock_client.call_log
    ensure
      Carnelian::Inference::Factory.define_singleton_method(:live_reachable?, original)
    end
  end

  test "includes full ordered thread messages in analyze context" do
    earlier = EmailMessage.create!(
      email_account: @account,
      remote_id: "analyze-0",
      thread_id: "thread-analyze-1",
      sender: "Alex Kim <alex@clera.ai>",
      subject: "Product Engineer @ Clera — quick chat?",
      body_plain: "Opening note about the Product Engineer seat at Clera.",
      snippet: "Opening note",
      received_at: Time.utc(2026, 5, 9, 15, 0, 0)
    )
    @opportunity = Carnelian::OpportunityCatalog::Opportunity.new(
      @opportunity.to_h.merge(
        message_count: 2,
        email_message_ids: [ earlier.id, @message.id ],
        provider_message_ids: [ earlier.remote_id, @message.remote_id ]
      )
    )

    Carnelian::OpportunityAnalyzeChat.new(
      opportunity: @opportunity,
      email_message: @message,
      thread_messages: [ earlier, @message ]
    ).call("Summarize the thread")

    blob = Carnelian::Inference::Factory.mock_client.call_log.last[:messages].map { |m| m[:content] }.join("\n")
    assert_match(/Thread \(oldest → newest\)/, blob)
    assert_match(/Message 1/, blob)
    assert_match(/Opening note about the Product Engineer seat/, blob)
    assert_match(/Message 2/, blob)
    assert_match(/Would love a quick chat/, blob)
    assert_match(/Message count: 2/, blob)
    assert_match(/Circles only receives a candidate after the user explicitly Confirms/, blob)
  end
end
