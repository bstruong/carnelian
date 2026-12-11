# frozen_string_literal: true

require "test_helper"

class OutreachCandidateV1Test < ActiveSupport::TestCase
  setup do
    @account = EmailAccount.create!(name: "Contract Mail", email: "contract_mail@example.com", active: true)
    @message = EmailMessage.create!(
      email_account: @account,
      remote_id: "contract-recruiter",
      thread_id: "thread-contract-recruiter",
      sender: "Alex Kim <alex@clera.ai>",
      subject: "Product Engineer role — quick chat?",
      body_plain: "I'm a technical recruiter with an open senior Rails role.",
      snippet: "Agency recruiter outreach",
      received_at: Time.utc(2026, 3, 15, 18, 0, 0)
    )
    @catalog = Carnelian::OpportunityCatalog.from_accounts([ @account ], year: 2026)
    @opportunity = @catalog.find(@message.id)
  end

  test "schema file is present and declares outreach.candidate.v1" do
    schema = Carnelian::Contracts::OutreachCandidateV1.schema

    assert_equal "outreach.candidate.v1", schema["title"]
    assert_includes schema["required"], "idempotency_key"
    assert_includes schema.dig("properties", "contact", "properties", "contact_kind", "enum"), "recruiter"
  end

  test "build_from_opportunity emits a valid contract payload" do
    result = Carnelian::Contracts::OutreachCandidateV1.build_from_opportunity(
      @opportunity,
      export_id: "export-test-1",
      exported_at: "2026-11-25T23:00:00Z"
    )

    assert result.ok?, result.errors.inspect
    payload = result.payload

    assert_equal "outreach.candidate.v1", payload["contract_version"]
    assert_equal "export-test-1", payload["export_id"]
    assert_equal 64, payload["idempotency_key"].length
    assert_equal "carnelian", payload.dig("producer", "app")
    assert_equal @message.id.to_s, payload.dig("producer", "candidate_id")
    assert_equal "alex@clera.ai", payload.dig("contact", "email")
    assert_equal "recruiter", payload.dig("contact", "contact_kind")
    assert_equal "Clera", payload.dig("opportunity", "company_name")
    assert_match(/Product Engineer/i, payload.dig("opportunity", "role_title"))
    assert_equal "inbound_new", payload.dig("opportunity", "stage")
    assert_equal "email", payload.dig("opportunity", "source")
    assert_equal "gmail", payload.dig("mailbox", "provider")
    assert_includes payload.dig("evidence", "provider_message_ids"), "contract-recruiter"
    assert_equal "thread-contract-recruiter", payload.dig("thread", "provider_thread_id")
  end

  test "validate rejects blank required contact email" do
    result = Carnelian::Contracts::OutreachCandidateV1.build_from_opportunity(@opportunity)
    payload = result.payload
    payload["contact"]["email"] = ""

    invalid = Carnelian::Contracts::OutreachCandidateV1.validate(payload)

    refute invalid.ok?
    assert_includes invalid.errors.join(" "), "contact.email"
  end

  test "catalog export_payload uses the shared contract builder" do
    payload = @catalog.export_payload(@opportunity)

    assert_equal "outreach.candidate.v1", payload["contract_version"]
    assert payload["idempotency_key"].present?
    assert_equal "Alex Kim", payload.dig("contact", "full_name")
  end
end
