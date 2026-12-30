# frozen_string_literal: true

module Carnelian
  module Inference
    class MockClient
      attr_reader :call_log

      def initialize
        @call_log = []
      end

      def chat_completion(model:, messages:, json_mode: true, temperature: 0.1, max_tokens: 450)
        @call_log << {
          model: model,
          messages: messages,
          json_mode: json_mode,
          max_tokens: max_tokens,
          called_at: Time.current
        }

        last_user = messages.reverse.find { |m| (m[:role] || m["role"]) == "user" }
        user_content = last_user&.dig(:content) || last_user&.dig("content") || ""
        generate_mock_response(user_content, json_mode: json_mode)
      end

      private

      def generate_mock_response(content, json_mode: true)
        str = content.to_s.downcase

        return analyze_chat_mock_response(str) unless json_mode

        if str.include?("ranker prior labels:")
          return classify_mock_response(str)
        end

        if str.include?("is_founder_or_operator_lead") || str.include?("founder/operator outreach")
          return founder_lead_mock_response(str)
        end

        if str.include?("is_personalized_recruiter_outreach") || str.include?("personalized recruiter/agency outreach")
          return recruiter_lead_mock_response(str)
        end

        if str.include?("extract tech stack") || str.include?('"tech_stack": ["typescript", "react"]')
          return tech_stack_mock_response(str)
        end

        if str.include?("postgres 17") || str.include?("elena rostova") || str.include?("cutover")
          {
            "category" => "client_inquiry",
            "urgency" => "P2",
            "confidence" => 0.92,
            "action_required" => true,
            "summary" => "Multi-party operational coordination regarding Q4 cutover deliverables and runbook deadlines.",
            "suggested_labels" => ["Projects/Client", "Action/P2-Pending"],
            "risk_indicators" => [],
            "action_items" => [
              {
                "task" => "Finalize Postgres 17 logical replication rollback runbook",
                "owner" => "Elena Rostova",
                "deadline" => "2026-10-18",
                "context" => "Q4 Homelab Cutover"
              },
              {
                "task" => "Apply k3s NetworkPolicy egress lock for namespace alpha",
                "owner" => "Marcus Vance",
                "deadline" => "2026-10-18",
                "context" => "Q4 Homelab Cutover"
              },
              {
                "task" => "Run billing webhook replay load test against Acme tenant",
                "owner" => "Devon Brooks",
                "deadline" => "2026-10-20",
                "context" => "Q4 Homelab Cutover"
              }
            ]
          }
        elsif str.include?("nvme") || str.include?("pcie") || str.include?("homelab-alerts")
          {
            "category" => "production_alert",
            "urgency" => "P1",
            "confidence" => 0.98,
            "action_required" => true,
            "summary" => "Critical storage capacity exhaustion on NVMe pool and GPU PCIe bus reset detected on lab-node.",
            "suggested_labels" => ["Action/P1-Urgent", "Homelab/Alerts"],
            "risk_indicators" => [],
            "action_items" => [
              {
                "task" => "Investigate NVMe storage exhaustion and GPU bus reset on lab-node",
                "owner" => "On-Call Engineer",
                "deadline" => "Immediate",
                "context" => "Watchtower homelab cluster"
              }
            ]
          }
        elsif str.include?("micros0ft") || str.include?("suspension") || str.include?("credential-update")
          {
            "category" => "phishing_threat",
            "urgency" => "P2",
            "confidence" => 0.96,
            "action_required" => true,
            "summary" => "Credential phishing attempt spoofing Microsoft 365 security notices with domain mismatch and SPF failure.",
            "suggested_labels" => ["Security/Quarantine"],
            "risk_indicators" => [
              "SPF fail for domain micros0ft-auth-verify.com",
              "DKIM signature verification failure",
              "Lookalike typosquatted domain detected",
              "Mismatched Reply-To address pointing to Russian TLD"
            ],
            "action_items" => []
          }
        elsif str.include?("postgres 17") || str.include?("elena rostova") || str.include?("cutover")
          {
            "category" => "client_inquiry",
            "urgency" => "P2",
            "confidence" => 0.92,
            "action_required" => true,
            "summary" => "Multi-party operational coordination regarding Q4 cutover deliverables and runbook deadlines.",
            "suggested_labels" => ["Projects/Client", "Action/P2-Pending"],
            "risk_indicators" => [],
            "action_items" => [
              {
                "task" => "Finalize Postgres 17 logical replication rollback runbook",
                "owner" => "Elena Rostova",
                "deadline" => "2026-10-18",
                "context" => "Q4 Homelab Cutover"
              },
              {
                "task" => "Apply k3s NetworkPolicy egress lock for namespace alpha",
                "owner" => "Marcus Vance",
                "deadline" => "2026-10-18",
                "context" => "Q4 Homelab Cutover"
              },
              {
                "task" => "Run billing webhook replay load test against Acme tenant",
                "owner" => "Devon Brooks",
                "deadline" => "2026-10-20",
                "context" => "Q4 Homelab Cutover"
              }
            ]
          }
        elsif str.include?("invoice") || str.include?("receipt") || str.include?("inv-")
          {
            "category" => "billing",
            "urgency" => "P3",
            "confidence" => 0.95,
            "action_required" => false,
            "summary" => "Payment receipt for October homelab compute subscription #INV-9821 ($149.00 USD).",
            "suggested_labels" => ["Finance/Invoices"],
            "risk_indicators" => [],
            "action_items" => []
          }
        elsif str.include?("backlink") || str.include?("promo") || str.include?("exclusive offer")
          {
            "category" => "newsletter",
            "urgency" => "P4",
            "confidence" => 0.94,
            "action_required" => false,
            "summary" => "Automated SEO promotional pitch offering search domain backlinks.",
            "suggested_labels" => ["Subscriptions/Newsletters"],
            "risk_indicators" => [],
            "action_items" => []
          }
        else
          {
            "category" => "general",
            "urgency" => "P3",
            "confidence" => 0.70,
            "action_required" => false,
            "summary" => "General incoming email requiring standard review.",
            "suggested_labels" => ["Inbox"],
            "risk_indicators" => [],
            "action_items" => []
          }
        end
      end

      def classify_mock_response(str)
        labels =
          if str.match?(/interview|greenhouse/)
            [ "Applications" ]
          elsif str.match?(/invoice|receipt/)
            [ "Receipts" ]
          elsif str.match?(/digest|newsletter|job alert/)
            [ "Digests" ]
          elsif str.match?(/phish|micros0ft/)
            [ "Security" ]
          else
            []
          end
        confidence = labels.empty? ? 0.55 : 0.92
        { "labels" => labels, "confidence" => confidence }
      end

      def analyze_chat_mock_response(str)
        raw_blob = (@call_log.last&.dig(:messages) || []).map { |m| m[:content] || m["content"] }.join("\n")
        company = raw_blob[/Company:\s*([^\n]+)/i, 1].to_s.strip.presence || "this company"
        role = raw_blob[/Role:\s*([^\n]+)/i, 1].to_s.strip.presence || "the role"

        if str.match?(/blast|mass|spam|real recruiter|personalized/)
          "Looks like personalized inbound outreach for #{company} (#{role}), not a generic blast. " \
            "Reasons on the opportunity and the sender line support Confirm after a quick skim. " \
            "Suggest only — I will not claim mail was sent or exported."
        elsif str.match?(/circles|draft|note|one[- ]?line/)
          "Suggested Circles note: #{company} · #{role} — inbound outreach worth a human skim before Confirm. " \
            "Export still requires your Confirm path; chat never pushes to Circles."
        elsif str.match?(/summar|what.*(ask|role)|fit/)
          "Summary: outreach about #{role} at #{company}. Stick to this email only; " \
            "Watchtower enrichment (if present) is advisory. Deterministic routing owns destination."
        else
          "Offline Analyze mock for #{company} · #{role}. Ask about fit, authenticity, or a Circles note draft. " \
            "Suggest only — no CRM writes."
        end
      end

      def tech_stack_mock_response(str)
        email_blob = str[/email:\s*(.*?)return strict json/m, 1] || str
        stack = []
        stack << "Rails" if email_blob.include?("rails")
        stack << "TypeScript" if email_blob.include?("typescript") || email_blob.include?("ts/")
        stack << "React" if email_blob.include?("react")
        stack << "Python" if email_blob.include?("python")
        stack << "LLM" if email_blob.match?(/\bllm|ai agents?\b/)
        {
          "tech_stack" => stack,
          "mentioned" => stack.any?
        }
      end

      def recruiter_lead_mock_response(str)
        email_blob = str[/email:\s*(.*?)return strict json/m, 1] || str

        if email_blob.match?(/jobalerts-noreply|donotreply@jobalert|job alerts? digest|recommended jobs/)
          {
            "is_personalized_recruiter_outreach" => false,
            "reject_reason" => "Automated job-alert digest",
            "recruiter_name" => "",
            "recruiter_email" => "",
            "recruiter_type" => "Unknown",
            "company" => "",
            "role_title" => "",
            "seniority" => "Unknown",
            "comp_signal" => "",
            "location_signal" => "Unknown",
            "tech_signals" => "",
            "summary" => "Job alert digest rejected.",
            "confidence" => 0.95
          }
        else
          {
            "is_personalized_recruiter_outreach" => true,
            "reject_reason" => nil,
            "recruiter_name" => "Jordan Recruiter",
            "recruiter_email" => "jordan@agency.example",
            "recruiter_type" => "Agency",
            "company" => "Example Startup",
            "role_title" => "Senior Software Engineer",
            "seniority" => "Senior",
            "comp_signal" => "$180k–$220k",
            "location_signal" => "SF Bay",
            "tech_stack" => [ "Rails", "TypeScript" ],
            "tech_signals" => "Rails, TypeScript",
            "summary" => "Agency recruiter reaching out about a senior engineering role.",
            "confidence" => 0.9
          }
        end
      end

      def founder_lead_mock_response(str)
        # Match against the EMAIL block only so instruction text mentioning
        # "reject recruiters" does not false-positive.
        email_blob = str[/email:\s*(.*?)return strict json/m, 1] || str

        if email_blob.match?(/talent\.example|i('m| am) a technical recruiter|talent partner with an open|staffing agency/)
          {
            "is_founder_or_operator_lead" => false,
            "reject_reason" => "Recruiter / agency outreach",
            "person_name" => "Mock Recruiter",
            "person_email" => "recruiter@example.com",
            "title" => "Other",
            "company" => "Agency",
            "company_stage" => "Unknown",
            "location_signal" => "Unknown",
            "outreach_intent" => "Other",
            "freelance_fit" => "Low",
            "summary" => "Recruiter outreach rejected for founder-leads export.",
            "confidence" => 0.95
          }
        else
          {
            "is_founder_or_operator_lead" => true,
            "reject_reason" => nil,
            "person_name" => "Alex Founder",
            "person_email" => "alex@startup.example",
            "title" => "Founder",
            "company" => "Startup Example",
            "company_stage" => "Seed",
            "location_signal" => "SF Bay",
            "outreach_intent" => "Hire help",
            "freelance_fit" => "High",
            "summary" => "Founder asking about freelance engineering help in San Francisco.",
            "confidence" => 0.91
          }
        end
      end
    end
  end
end
