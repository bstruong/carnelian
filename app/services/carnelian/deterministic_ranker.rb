# frozen_string_literal: true

module Carnelian
  # Homelab-local ranking: destination and score without calling an LLM.
  class DeterministicRanker
    Decision = Struct.new(
      :destination, :urgency, :category, :score, :suggested_labels,
      :reasons, :confidence, :action_required, :needs_approval,
      keyword_init: true
    )

    OPS_PATTERNS = [
      /pagerduty/i, /grafana/i, /prometheus/i, /\buptime\b/i, /nagios/i,
      /sre@/i, /homelab-alerts@/i,
      /\balert(manager)?@/i
    ].freeze


    # Strong transactional receipts beat Gmail Promotions / deal language.
    STRONG_RECEIPT_PATTERNS = [
      /order (is )?complete/i, /payment (received|confirmation)/i,
      /thanks for your (order|purchase)/i, /charged \$?/i,
      /\bordered\s+\d+\s+items?\b/i, /order confirmation/i,
      /refund confirmation/i, /\byour refund\b/i,
      /payment (processed|successful)/i
    ].freeze

    RECEIPT_PATTERNS = (STRONG_RECEIPT_PATTERNS + [ /receipt/i ]).freeze

    INVOICE_ACTION_PATTERNS = [
      /invoice.*(due|overdue|pay now|payment required)/i, /payment (required|failed|declined)/i,
      /past due/i, /balance due/i
    ].freeze

    # Avoid bare /\btracking\b/ — recruiting mail often embeds Nylas/Yesware
    # tracking.* URLs and was misfiled as Shipping (e.g. Quanta outreach).
    SHIPPING_PATTERNS = [
      /\bshipped\b/i, /\bdelivered\b/i, /out for delivery/i,
      /\btracking (number|id|#|code|info|link)\b/i,
      /\b(package|order|shipment|parcel)\s+tracking\b/i,
      /\btrack(ing)?\s+(your|this|my)\s+(package|order|shipment|parcel)\b/i,
      /delivery (update|scheduled)/i, /arriving (today|tomorrow)/i,
      /package (is )?(on the way|shipped|delivered)/i
    ].freeze

    SHIPPING_EXCEPTION_PATTERNS = [
      /delivery (failed|exception|delayed)/i, /unable to deliver/i,
      /address (problem|required)/i, /action required/i
    ].freeze

    ACTION_PATTERNS = [
      /action required/i, /please (review|confirm|reply|respond|approve|sign)/i,
      /deadline/i, /due (today|tomorrow|by)/i, /\?$/
    ].freeze

    PROMOTION_PATTERNS = [
      /sale/i, /deal/i, /save \d+%/i, /exclusive offer/i, /coupon/i,
      /clearance/i, /limited time/i, /shop now/i
    ].freeze

    JOB_ALERT_SENDER_PATTERNS = [
      /\Ajobalerts?-noreply@/i,
      /@jobalert\.indeed\.com\z/i,
      /@alert\.indeed\.com\z/i,
      /@hi\.wellfound\.com\z/i,
      /@mail\.wellfound\.com\z/i,
      /@email\.glassdoor\.com\z/i,
      /@e\.glassdoor\.com\z/i,
      /@ziprecruiter\.com\z/i,
      /@messages\.ziprecruiter\.com\z/i,
      /@dice\.com\z/i,
      /@talent\.linkedin\.com\z/i,
      # Clera / Built In job-alert digests (not human recruiter outreach).
      /@mail\.getclera\.com\z/i,
      /@getclera\.com\z/i,
      /@builtin\.com\z/i,
      /@mail\.builtin\.com\z/i
    ].freeze

    JOB_ALERT_CONTENT_PATTERNS = [
      /\bjob alerts?\b/i,
      /\bnew jobs?:\b/i,
      /\bis hiring:\b/i,
      /\b\d+\s+more jobs?\b/i,
      /\bjobs? that might interest you\b/i,
      /\brecommended jobs?\b/i,
      /\bnew software engineering job matches\b/i,
      /\b\d+\s+new roles? for\b/i
    ].freeze

    ATS_PLATFORM_SENDER_PATTERNS = [
      /@[^@]*greenhouse\.io\z/i,
      /@greenhouse-mail\.com\z/i,
      /@hire\.lever\.co\z/i,
      /@email\.lever\.co\z/i,
      /@[^@]*\.ashbyhq\.com\z/i,
      /@ashbyhq\.com\z/i,
      /@[^@]*workablemail\.com\z/i,
      /@smartrecruiters\.com\z/i,
      /@[^@]*\.icims\.com\z/i,
      /@myworkday\.com\z/i,
      /@[^@]*\.myworkday\.com\z/i,
      /@jobvite\.com\z/i,
      /@applytojob\.com\z/i,
      /@[^@]*\.bamboohr\.com\z/i
    ].freeze

    INTERVIEW_CONTENT_PATTERNS = [
      /\bcoderpad\b/i, /\btake[-\s]?home\b/i,
      /\bschedule (your |an |the )?(interview|onsite)\b/i,
      /\binterview (time|slot|confirmation|invite|invitation)\b/i,
      /\bconfirm your interview\b/i
    ].freeze

    MOCK_INTERVIEW_PATTERNS = [
      /tryexponent\.com/i,
      /\bmock[-\s]?interviews?\b/i,
      /\bpractice interviews?\b/i
    ].freeze

    SECURITY_NOTICE_PATTERNS = [
      /security\s+alert/i, /new sign-?in/i, /sign-?in (alert|attempt|detected)/i,
      /unusual (sign-?in|login|activity)/i, /verification code/i, /one[- ]time (code|password|passcode)/i,
      /\b(otp|2fa|two[- ]factor)\b/i, /your (login |sign-?in )?code is/i,
      /ssh key (added|created)/i, /new ssh key/i,
      /password (reset|changed)/i, /reset your password/i,
      /data[- ]sharing/i, /shared (your )?(google )?account data/i,
      /third[- ]party (app|access|data)/i, /account data (was )?shared/i
    ].freeze

    EVENT_SENDER_PATTERNS = [
      /luma-mail\.com\z/i,
      /@lu\.ma\z/i,
      /meetup\.com\z/i,
      /eventbrite\.com\z/i
    ].freeze

    EVENT_CONTENT_PATTERNS = [
      /\bmeetup\b/i,
      /\beventbrite\b/i,
      /\bcommunity event\b/i
    ].freeze

    ATS_STATUS_CONTENT_PATTERNS = [
      /thank(s| you) for (your )?appl(y|ying|ication)/i,
      /application (has been )?received/i,
      /we received your application/i,
      /your application (to|for|was|has|is)\b/i,
      /application submitted/i,
      /application status/i,
      /update on your application/i,
      /regarding your application/i,
      /\bats confirmation\b/i
    ].freeze

    NOREPLY_SENDER_PATTERNS = [
      /\A(no[\-_]?reply|donotreply|do[\-_]?not[\-_]?reply|notifications?)\b/i,
      /\A(careers|recruiting|talent|jobs|applications?)@/i
    ].freeze

    attr_reader :email_message, :account

    # Shared skip helper for UI queues (Opportunities) and ATS filing.
    def self.noreply_like_address?(address)
      normalized = address.to_s.strip.downcase
      return false if normalized.blank?

      local = normalized.split("@", 2).first.to_s
      NOREPLY_SENDER_PATTERNS.any? { |pattern| normalized.match?(pattern) || local.match?(pattern) }
    end

    def initialize(email_message)
      @email_message = email_message
      @account = email_message.email_account
    end

    def rank
      if phishing_signal?
        return decision(
          destination: "suspect",
          urgency: "P1",
          category: "Security",
          score: 95,
          labels: [ "Security" ],
          reasons: phishing_reasons,
          confidence: 0.9,
          action_required: true,
          needs_approval: !truthy?(account.settings_data["auto_quarantine_phishing"])
        )
      end

      if (rule = SenderRule.match_for(account, email_message.sender))
        return from_sender_rule(rule)
      end

      if sent_by_account?
        return decision(
          destination: "hold",
          urgency: "P4",
          category: nil,
          score: 20,
          labels: [],
          reasons: [ "Account sent mail" ],
          confidence: 0.95,
          action_required: false,
          needs_approval: false
        )
      end

      if spam_signal?
        return passive_decision("Spam label detected", score: 0)
      end

      # Job alerts and ATS confirmations beat receipt/shipping so Indeed digests
      # and "Thanks for applying" mail are not filed as purchases or deliveries.
      if job_alert_signal?
        return decision(
          destination: "briefing",
          urgency: "P4",
          category: "Digests",
          score: 15,
          labels: [ "Digests" ],
          reasons: [ "Job alert digest" ],
          confidence: 0.9,
          action_required: false,
          needs_approval: false
        )
      end

      if application_status_signal?
        return decision(
          destination: "hold",
          urgency: "P4",
          category: "Applications",
          score: 30,
          labels: [ "Applications" ],
          reasons: [ "Job application status / ATS confirmation" ],
          confidence: 0.88,
          action_required: false,
          needs_approval: false
        )
      end

      if interview_signal?
        return decision(
          destination: "focus",
          urgency: "P2",
          category: "Interviews",
          score: 84,
          labels: [ "Interviews" ],
          reasons: [ "Interview scheduling, take-home, or calendar invitation" ],
          confidence: 0.88,
          action_required: true,
          needs_approval: false
        )
      end

      if event_signal?
        return decision(
          destination: "hold",
          urgency: "P4",
          category: "Events",
          score: 28,
          labels: [ "Events" ],
          reasons: [ "Event invitation or reminder" ],
          confidence: 0.86,
          action_required: false,
          needs_approval: false
        )
      end

      if security_notice_signal?
        return decision(
          destination: "hold",
          urgency: "P2",
          category: "Security",
          score: 55,
          labels: [ "Security" ],
          reasons: [ "Account security notice" ],
          confidence: 0.9,
          action_required: false,
          needs_approval: false
        )
      end

      # Receipts and shipping beat promotions so Amazon/Audible transaction mail
      # is not buried by deal language or Gmail's Promotions bucket.
      if receipt_signal?
        return decision(
          destination: "hold",
          urgency: "P4",
          category: nil,
          score: 20,
          labels: [],
          reasons: [ "Completed purchase or payment receipt" ],
          confidence: 0.9,
          action_required: false,
          needs_approval: false
        )
      end

      if shipping_signal? || shipping_exception_signal?
        exception = shipping_exception_signal?
        return decision(
          destination: exception ? "focus" : "hold",
          urgency: exception ? "P2" : "P4",
          category: nil,
          score: exception ? 78 : 25,
          labels: [],
          reasons: [ exception ? "Shipping exception needs attention" : "Routine shipping update" ],
          confidence: 0.88,
          action_required: exception,
          needs_approval: false
        )
      end

      if promotion_signal?
        return passive_decision("Promotional mail suppressed", score: 5)
      end

      if ops_signal?
        return decision(
          destination: "focus",
          urgency: "P1",
          category: nil,
          score: 92,
          labels: [],
          reasons: [ "Operational alert needs attention" ],
          confidence: 0.9,
          action_required: true,
          needs_approval: false
        )
      end

      if invoice_action_signal?
        return decision(
          destination: "focus",
          urgency: "P2",
          category: nil,
          score: 82,
          labels: [],
          reasons: [ "Payment or invoice action required" ],
          confidence: 0.85,
          action_required: true,
          needs_approval: false
        )
      end

      if linkedin_address? && linkedin_dm_signal?
        return decision(
          destination: "focus",
          urgency: "P2",
          category: nil,
          score: 80,
          labels: [],
          reasons: [ "LinkedIn direct message" ],
          confidence: 0.9,
          action_required: true,
          needs_approval: false
        )
      end

      if linkedin_dms_only? && linkedin_address?
        return passive_decision("LinkedIn noise suppressed", score: 5)
      end

      if briefing_signal?
        return decision(
          destination: "briefing",
          urgency: "P4",
          category: "Digests",
          score: 25,
          labels: [ "Digests" ],
          reasons: [ "List or bulk mail headers detected" ],
          confidence: 0.85,
          action_required: false,
          needs_approval: false
        )
      end

      score, reasons = actionability_score
      if score >= 60
        return decision(
          destination: "focus",
          urgency: score >= 85 ? "P1" : "P2",
          category: nil,
          score: score,
          labels: [],
          reasons: reasons,
          confidence: 0.75,
          action_required: true,
          needs_approval: false
        )
      end

      decision(
        destination: "hold",
        urgency: "P4",
        category: nil,
        score: 35,
        labels: [],
        reasons: [ "Unknown sender; deferred to Hold by default" ],
        confidence: 0.6,
        action_required: false,
        needs_approval: false
      )
    end

    private

    def from_sender_rule(rule)
      destination = Carnelian::RoutingService.new(account).normalize_destination(rule.destination)
      labels = Carnelian::RoutingService.new(account).labels_for_destination(destination)
      target = rule.target_label.to_s.presence
      labels = (labels + [ target ]).uniq if target
      urgency = destination == "focus" ? "P2" : (destination == "suspect" ? "P1" : "P4")
      category =
        if target && SenderRule::TARGET_LABELS.include?(target)
          target
        else
          case destination
          when "briefing" then "Digests"
          when "suspect" then "Security"
          end
        end

      decision(
        destination: destination,
        urgency: urgency,
        category: category,
        score: destination == "focus" ? 85 : 20,
        labels: labels,
        reasons: [ "Sender training rule #{rule.pattern} → #{destination}" ],
        confidence: 1.0,
        action_required: destination == "focus",
        needs_approval: false
      )
    end

    def decision(destination:, urgency:, category:, score:, labels:, reasons:, confidence:, action_required:, needs_approval:)
      Decision.new(
        destination: destination,
        urgency: urgency,
        category: category,
        score: score,
        suggested_labels: labels,
        reasons: reasons,
        confidence: confidence,
        action_required: action_required,
        needs_approval: needs_approval
      )
    end

    def passive_decision(reason, score:)
      decision(
        destination: "mute",
        urgency: "P4",
        category: nil,
        score: score,
        labels: [],
        reasons: [ reason ],
        confidence: 0.95,
        action_required: false,
        needs_approval: false
      )
    end

    def headers
      email_message.raw_headers_data
    end

    def phishing_signal?
      spf = headers["Received-SPF"].to_s.downcase
      dkim = headers["DKIM-Signature"].to_s.downcase
      reply_to = headers["Reply-To"].to_s
      subject = email_message.subject.to_s
      body = email_message.body_plain.to_s

      spf_fail = spf.include?("fail")
      dkim_fail = dkim.include?("verification failed") || dkim.include?("fail")
      spoof_subject = subject.match?(/account (suspension|verify|locked)|urgent.*(password|credential|microsoft|google)/i)
      odd_reply = reply_to.present? && !reply_to.downcase.include?(SenderRule.extract_address(email_message.sender).split("@").last.to_s)

      return false if event_sender? && !spoof_subject && !body.match?(/re-?authenticate|verify your (account|credentials)/i)

      (spf_fail || dkim_fail) && (spoof_subject || odd_reply || body.match?(/re-?authenticate|verify your (account|credentials)/i))
    end

    def phishing_reasons
      reasons = []
      reasons << "SPF failure" if headers["Received-SPF"].to_s.downcase.include?("fail")
      reasons << "DKIM failure" if headers["DKIM-Signature"].to_s.downcase.include?("fail")
      reasons << "Suspicious credential / brand language" if email_message.subject.to_s.match?(/account|verify|password|microsoft|google/i)
      reasons << "Reply-To domain mismatch" if headers["Reply-To"].present?
      reasons.presence || [ "Phishing heuristics matched" ]
    end

    def briefing_signal?
      headers.key?("List-Unsubscribe") ||
        headers.key?("List-Id") ||
        headers["Precedence"].to_s.downcase.include?("bulk") ||
        headers["X-Mailer"].to_s.match?(/mailchimp|sendgrid|newsletter/i) ||
        email_message.subject.to_s.match?(/unsubscribe|newsletter|weekly digest/i)
    end

    def explicit_focus_history?
      address = SenderRule.extract_address(email_message.sender)
      return false if address.blank?

      stat = account.sender_stats.find_by(address: address)
      stat&.focus_count.to_i >= 1 ||
        account.sender_rules.exists?(pattern: address, destination: %w[focus inbox])
    end

    def security_notice_signal?
      SECURITY_NOTICE_PATTERNS.any? { |pattern| content.match?(pattern) }
    end

    def sent_by_account?
      gmail_labels.include?("SENT")
    end

    def event_sender?
      address = SenderRule.extract_address(email_message.sender)
      EVENT_SENDER_PATTERNS.any? { |pattern| address.match?(pattern) }
    end

    def ops_signal?
      sender_subject = [ email_message.sender, email_message.subject ].join(" ")
      OPS_PATTERNS.any? { |re| sender_subject.match?(re) }
    end


    def content
      @content ||= [
        email_message.sender, email_message.subject, email_message.snippet,
        email_message.body_plain
      ].join(" ")
    end

    def gmail_labels
      email_message.remote_labels_data.map(&:to_s)
    end

    def spam_signal?
      gmail_labels.include?("SPAM")
    end

    def job_alert_signal?
      address = SenderRule.extract_address(email_message.sender)
      return true if JOB_ALERT_SENDER_PATTERNS.any? { |pattern| address.match?(pattern) }

      sender_and_subject = [ email_message.sender, email_message.subject ].join(" ")
      JOB_ALERT_CONTENT_PATTERNS.any? { |pattern| sender_and_subject.match?(pattern) }
    end

    def linkedin_dms_only?
      truthy?(account.settings_data["linkedin_dms_only"])
    end

    def linkedin_address?
      address = SenderRule.extract_address(email_message.sender)
      address.end_with?("@linkedin.com") || address.end_with?(".linkedin.com")
    end

    def linkedin_dm_signal?
      email_message.sender.to_s.match?(/\(via LinkedIn\)/i)
    end

    def file_job_applications?
      truthy?(account.settings_data["file_job_applications"])
    end

    def interview_signal?
      return false if mock_interview_signal?

      address = SenderRule.extract_address(email_message.sender)
      return true if address.match?(/coderpad\.io\z/i)
      return true if INTERVIEW_CONTENT_PATTERNS.any? { |pattern| content.match?(pattern) }

      calendar_invitation? && content.match?(/interview|onsite|on-site|coderpad|take[-\s]?home/i)
    end

    def mock_interview_signal?
      MOCK_INTERVIEW_PATTERNS.any? { |pattern| content.match?(pattern) }
    end

    def event_signal?
      return true if event_sender?

      EVENT_CONTENT_PATTERNS.any? { |pattern| content.match?(pattern) }
    end

    def calendar_invitation?
      headers["Content-Type"].to_s.match?(/text\/calendar/i) ||
        email_message.subject.to_s.match?(/\A(invitation|updated invitation):/i)
    end

    def application_status_signal?
      address = SenderRule.extract_address(email_message.sender)
      return true if ATS_PLATFORM_SENDER_PATTERNS.any? { |pattern| address.match?(pattern) }

      return false unless file_job_applications?

      noreply_like_sender?(address) &&
        ATS_STATUS_CONTENT_PATTERNS.any? { |pattern| content.match?(pattern) }
    end

    def noreply_like_sender?(address = SenderRule.extract_address(email_message.sender))
      self.class.noreply_like_address?(address)
    end

    def promotion_signal?
      gmail_labels.include?("CATEGORY_PROMOTIONS") ||
        PROMOTION_PATTERNS.any? { |pattern| content.match?(pattern) }
    end

    def receipt_signal?
      return true if STRONG_RECEIPT_PATTERNS.any? { |pattern| content.match?(pattern) }
      # Bare "receipt" in CATEGORY_PROMOTIONS is usually a promo lure, not a purchase record.
      return false if gmail_labels.include?("CATEGORY_PROMOTIONS")

      content.match?(/receipt/i)
    end

    def invoice_action_signal?
      INVOICE_ACTION_PATTERNS.any? { |pattern| content.match?(pattern) }
    end

    def shipping_signal?
      SHIPPING_PATTERNS.any? { |pattern| content.match?(pattern) }
    end

    def shipping_exception_signal?
      SHIPPING_EXCEPTION_PATTERNS.any? { |pattern| content.match?(pattern) }
    end

    def actionability_score
      score = 20
      reasons = []

      if ACTION_PATTERNS.any? { |pattern| content.match?(pattern) }
        score += 35
        reasons << "Direct request, question, or deadline detected"
      end
      if explicit_focus_history?
        score += 25
        reasons << "Previously trained as important"
      end
      if email_message.thread_id.present? &&
          account.email_messages.where(thread_id: email_message.thread_id).where.not(id: email_message.id).exists?
        score += 15
        reasons << "Active conversation thread"
      end
      if gmail_labels.include?("IMPORTANT")
        score += 15
        reasons << "Marked important in Gmail"
      end
      if briefing_signal?
        score -= 30
        reasons << "Bulk or list mail"
      end

      [ score.clamp(0, 100), reasons.presence || [ "No strong action signal" ] ]
    end

    def truthy?(value)
      value == true || value.to_s == "true" || value.to_s == "1"
    end
  end
end
