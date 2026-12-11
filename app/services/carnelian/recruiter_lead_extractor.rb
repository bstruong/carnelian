# frozen_string_literal: true

module Carnelian
  # Watchtower verification + structured extract for personalized recruiter demand.
  # Never mutates triage destinations (AGENTS.md invariant).
  class RecruiterLeadExtractor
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
      @client = client || FounderLeadExtractor.default_client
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
      accepted = truthy?(payload["is_personalized_recruiter_outreach"])
      reject_reason = accepted ? nil : (payload["reject_reason"].presence || "Watchtower rejected recruiter outreach")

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
        You classify inbound email to measure job-market demand for a software engineer.

        ACCEPT only personalized recruiter, sourcer, talent-partner, or hiring-manager
        outreach about a role (agency or in-house). The sender must be a human reaching
        out about an opportunity.

        REJECT automated job-alert digests, noreply newsletters, founder/operator
        partnership coffee chats that are not recruiting, receipts, and mass marketing.

        When a tech stack is stated (languages, frameworks, databases, cloud, ML),
        copy those concrete names into tech_stack. Leave tech_stack empty if none
        are mentioned — do not invent.

        Return STRICT JSON only matching the schema in the user message.
      PROMPT
    end

    def user_prompt
      triage = email_message.triage_record
      labels = Array(email_message.remote_labels_data) | Array(triage&.suggested_labels_data) | Array(triage&.applied_labels_data)
      reasons = Array(candidate&.deterministic_reasons)

      <<~PROMPT
        Evaluate whether this email is personalized recruiter/agency outreach (not a job-alert digest).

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
          "is_personalized_recruiter_outreach": true,
          "reject_reason": null,
          "recruiter_name": "",
          "recruiter_email": "",
          "recruiter_type": "Agency | In-house | Sourcer | Unknown",
          "company": "",
          "role_title": "",
          "seniority": "Junior | Mid | Senior | Staff | Principal | Unknown",
          "comp_signal": "",
          "location_signal": "SF Bay | Remote | Hybrid | Unknown",
          "tech_stack": ["TypeScript", "Rails"],
          "tech_signals": "",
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
      stack = Carnelian::TechStackExtractor.merge_signals(
        Array(hash["tech_stack"]).join(", "),
        hash["tech_signals"],
        scanned.join(", ")
      )
      {
        "is_personalized_recruiter_outreach" => truthy?(hash["is_personalized_recruiter_outreach"]),
        "reject_reason" => hash["reject_reason"],
        "recruiter_name" => hash["recruiter_name"].to_s,
        "recruiter_email" => usable_string(hash["recruiter_email"]) || SenderRule.extract_address(email_message.sender),
        "recruiter_type" => usable_string(hash["recruiter_type"]) || "Unknown",
        "company" => hash["company"].to_s,
        "role_title" => hash["role_title"].to_s,
        "seniority" => usable_string(hash["seniority"]) || "Unknown",
        "comp_signal" => hash["comp_signal"].to_s,
        "location_signal" => usable_string(hash["location_signal"]) || "Unknown",
        "tech_stack" => stack,
        "tech_signals" => stack,
        "summary" => hash["summary"].to_s,
        "confidence" => hash["confidence"].to_f
      }
    end

    def truthy?(value)
      value == true || value.to_s == "true" || value.to_s == "1"
    end

    def usable_string(value)
      str = value.to_s.strip
      return nil if str.blank? || str.casecmp("unknown").zero? || str == "null" || str == "n/a"

      str
    end
  end
end
