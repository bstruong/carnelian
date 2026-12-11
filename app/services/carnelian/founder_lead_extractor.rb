# frozen_string_literal: true

module Carnelian
  # Watchtower verification + structured extract for founder/operator leads.
  # Never mutates triage destinations (AGENTS.md invariant).
  class FounderLeadExtractor
    DEFAULT_MODEL = "gemma4-27b"

    Result = Struct.new(
      :accepted?,
      :payload,
      :reject_reason,
      :model,
      keyword_init: true
    )

    attr_reader :email_message, :account, :model, :client, :candidate

    def initialize(email_message, candidate: nil, model: nil, client: nil)
      @email_message = email_message
      @account = email_message.email_account
      @candidate = candidate
      @model = model.presence || account.settings_data["deep_audit_model_preset"].presence || DEFAULT_MODEL
      @client = client || default_client
    end

    def self.default_client(timeout: 180)
      if Rails.env.test? || ENV["CARNELIAN_OFFLINE_MODE"] == "true" || ENV["BETA_OFFLINE_MODE"] == "true"
        Carnelian::Inference::Factory.client
      else
        Carnelian::Inference::Client.new(
          base_url: ENV["CARNELIAN_INFERENCE_URL"].presence || ENV["OPENAI_BASE_URL"].presence,
          timeout: timeout
        )
      end
    end

    def default_client
      self.class.default_client
    end

    def extract!
      raw = client.chat_completion(
        model: model,
        messages: [
          { role: "system", content: system_prompt },
          { role: "user", content: user_prompt }
        ],
        json_mode: true,
        temperature: 0.1,
        max_tokens: 500
      )

      payload = normalize(raw)
      accepted = truthy?(payload["is_founder_or_operator_lead"])
      reject_reason = accepted ? nil : (payload["reject_reason"].presence || "Watchtower rejected lead")

      Result.new(
        accepted?: accepted,
        payload: payload,
        reject_reason: reject_reason,
        model: model
      )
    rescue StandardError => e
      Result.new(
        accepted?: false,
        payload: {},
        reject_reason: "Extractor error: #{e.message}",
        model: model
      )
    end

    private

    def system_prompt
      <<~PROMPT
        You classify inbound email for a freelance engineer building a leads list of
        San Francisco startup founders and operators.

        ACCEPT only when the sender is a founder, co-founder, CEO/CTO/COO, or operating
        leader at a startup/company reaching out as a human (hire help, partnership,
        advice, intro).

        REJECT recruiters, talent partners, sourcers, staffing agencies, job digests,
        ATS application robots, newsletters, and LinkedIn notification noise.

        If the email names a concrete tech stack, include those names in tech_stack;
        otherwise leave tech_stack empty.

        Return STRICT JSON only matching the schema in the user message.
      PROMPT
    end

    def user_prompt
      triage = email_message.triage_record
      labels = Array(email_message.remote_labels_data) | Array(triage&.suggested_labels_data) | Array(triage&.applied_labels_data)
      reasons = Array(candidate&.deterministic_reasons)

      <<~PROMPT
        Evaluate whether this email is founder/operator outreach (not a recruiter).

        EMAIL:
        Date: #{email_message.received_at&.strftime("%Y-%m-%d") || "unknown"}
        Account: #{account.email}
        From: #{email_message.sender}
        Subject: #{email_message.subject}
        Labels: #{labels.join(", ")}
        Deterministic reasons: #{reasons.join("; ")}
        Snippet: #{email_message.snippet.to_s.truncate(400)}
        Body:
        #{email_message.body_plain.to_s.truncate(2_500)}

        RETURN STRICT JSON ONLY:
        {
          "is_founder_or_operator_lead": true,
          "reject_reason": null,
          "person_name": "",
          "person_email": "",
          "title": "Founder | CEO | CTO | Operator | Other",
          "company": "",
          "company_stage": "Stealth | Pre-seed | Seed | A+ | Unknown",
          "location_signal": "SF Bay | Remote | Unknown",
          "outreach_intent": "Hire help | Partnership | Advice | Intro | Other",
          "freelance_fit": "High | Medium | Low | Unknown",
          "tech_stack": ["TypeScript", "Rails"],
          "summary": "1 sentence",
          "confidence": 0.0
        }
      PROMPT
    end

    def normalize(raw)
      hash = raw.is_a?(Hash) ? raw : {}
      scanned = Carnelian::TechStackExtractor.scan_text(
        [ email_message.subject, email_message.snippet, email_message.body_plain.to_s.truncate(4_000) ].join("\n")
      )
      stack = Carnelian::TechStackExtractor.merge_signals(Array(hash["tech_stack"]).join(", "), scanned.join(", "))
      {
        "is_founder_or_operator_lead" => truthy?(hash["is_founder_or_operator_lead"]),
        "reject_reason" => hash["reject_reason"],
        "person_name" => hash["person_name"].to_s,
        "person_email" => hash["person_email"].presence || SenderRule.extract_address(email_message.sender),
        "title" => hash["title"].presence || "Other",
        "company" => hash["company"].to_s,
        "company_stage" => hash["company_stage"].presence || "Unknown",
        "location_signal" => hash["location_signal"].presence || "Unknown",
        "outreach_intent" => hash["outreach_intent"].presence || "Other",
        "tech_stack" => stack,
        "tech_signals" => stack,
        "freelance_fit" => hash["freelance_fit"].presence || "Unknown",
        "summary" => hash["summary"].to_s,
        "confidence" => hash["confidence"].to_f
      }
    end

    def truthy?(value)
      value == true || value.to_s == "true" || value.to_s == "1"
    end
  end
end
