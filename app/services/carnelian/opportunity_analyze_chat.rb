# frozen_string_literal: true

module Carnelian
  # One-shot Analyze chat turn scoped to a single Opportunity thread.
  # Decide-only in Carnelian — never touches routing, Circles export, or other mailbox context.
  class OpportunityAnalyzeChat
    BODY_LIMIT = 3_000
    SNIPPET_LIMIT = 400
    THREAD_BODY_LIMIT = 2_000
    HISTORY_LIMIT = 12
    DEFAULT_MODEL = Carnelian::DEFAULT_MODEL_PRESET
    TIMEOUT = 90

    Result = Struct.new(:user_message, :assistant_message, :error, :offline, keyword_init: true)

    SYSTEM_PROMPT = <<~PROMPT.freeze
      You are Carnelian Analyze — a suggest-only assistant on the Opportunities detail page.
      Scope: answer only about the current opportunity email thread provided in context.
      Help the user decide in Carnelian (fit, authenticity, reply sketch, Circles note draft).
      Never claim mail was sent, applied, or exported to Circles.
      Circles only receives a candidate after the user explicitly Confirms — not from this chat.
      Deterministic routing owns inbox destination; you enrich understanding only.
      Keep replies concise (a few short paragraphs or bullets). No tools. No CRM writes.
    PROMPT

    def initialize(opportunity:, email_message:, thread_messages: nil, history: [], client: nil)
      @opportunity = opportunity
      @email_message = email_message
      @thread_messages = normalize_thread_messages(thread_messages, email_message)
      @history = Array(history).last(HISTORY_LIMIT)
      @client = client
    end

    def call(user_text)
      text = user_text.to_s.strip
      return Result.new(user_message: text, assistant_message: nil, error: "Ask a question about this email.", offline: offline?) if text.blank?

      reply = inference_client.chat_completion(
        model: model_name,
        messages: build_messages(text),
        json_mode: false,
        temperature: 0.3,
        max_tokens: 700
      )

      Result.new(
        user_message: text,
        assistant_message: reply.to_s.strip.presence || "No reply from the local model.",
        error: nil,
        offline: offline?
      )
    rescue StandardError => e
      Rails.logger.warn("[Carnelian::OpportunityAnalyzeChat] #{e.class}: #{e.message}")
      Result.new(
        user_message: text,
        assistant_message: nil,
        error: "Inference unavailable — #{graceful_error(e)}",
        offline: offline?
      )
    end

    private

    def normalize_thread_messages(thread_messages, email_message)
      msgs = Array(thread_messages).compact
      return msgs if msgs.any?
      return [ email_message ] if email_message

      []
    end

    def offline?
      ENV["CARNELIAN_OFFLINE_MODE"] == "true" || ENV["BETA_OFFLINE_MODE"] == "true"
    end

    def inference_client
      return @client if @client
      return Carnelian::Inference::Factory.mock_client if prefer_mock_inference?

      unless Carnelian::Inference::Factory.live_reachable?
        endpoint = Carnelian::Inference::Client.resolved_base_url
        Rails.logger.warn("[Carnelian::OpportunityAnalyzeChat] Inference unreachable at #{endpoint}; refusing silent MockClient")
        raise Errno::EHOSTUNREACH, "Inference endpoint unreachable (#{endpoint})"
      end

      Carnelian::Inference::Client.new(timeout: TIMEOUT)
    end

    # Offline mode and the test suite use MockClient. Live dogfood must never
    # silently stub when Watchtower/inference is down (e.g. homelab reboot).
    def prefer_mock_inference?
      offline? || Rails.env.test?
    end

    def model_name
      account = @email_message&.email_account || @thread_messages.first&.email_account
      account&.settings_data&.dig("model_preset").presence || DEFAULT_MODEL
    end

    def build_messages(user_text)
      messages = [
        { role: "system", content: SYSTEM_PROMPT },
        { role: "user", content: context_block }
      ]
      @history.each do |turn|
        role = turn[:role] || turn["role"]
        content = turn[:content] || turn["content"]
        next if role.blank? || content.blank?

        messages << { role: role.to_s, content: content.to_s }
      end
      messages << { role: "user", content: user_text }
      messages
    end

    def context_block
      opp = @opportunity
      msg = @email_message || @thread_messages.last
      triage = msg&.triage_record

      lines = [
        "Analyze context for this opportunity thread only:",
        "Company: #{opp.company}",
        "Role: #{opp.role}",
        "Kind: #{opp.kind}",
        "Signal: #{opp.signal}",
        "From: #{opp.from_name} <#{opp.from_email}>",
        "Subject: #{opp.subject}",
        "Mailbox: #{opp.mailbox_email}",
        "Message count: #{@thread_messages.size.positive? ? @thread_messages.size : (opp.message_count || 1)}",
        "Reasons: #{Array(opp.reasons).join('; ')}"
      ]

      if @thread_messages.size > 1
        lines << "Thread (oldest → newest):"
        @thread_messages.each_with_index do |thread_msg, index|
          lines << thread_message_block(thread_msg, index + 1)
        end
      elsif msg
        lines << "Received: #{msg.received_at}"
        lines << "Snippet: #{msg.snippet.to_s.truncate(SNIPPET_LIMIT)}"
        body = email_body(msg, limit: BODY_LIMIT)
        lines << "Body:\n#{body}" if body.present?
      end

      if triage&.summary.present?
        lines << "Watchtower summary: #{triage.summary}"
        risks = triage.risk_indicators_data
        lines << "Risks: #{risks.join('; ')}" if risks.any?
        items = triage.action_items_data
        lines << "Action items: #{items.map { |i| i['task'] || i[:task] }.compact.join('; ')}" if items.any?
      end

      lines.join("\n")
    end

    def thread_message_block(msg, position)
      body = email_body(msg, limit: THREAD_BODY_LIMIT)
      chunk = [
        "--- Message #{position} ---",
        "From: #{msg.sender}",
        "Subject: #{msg.subject}",
        "Received: #{msg.received_at}",
        "Snippet: #{msg.snippet.to_s.truncate(SNIPPET_LIMIT)}"
      ]
      chunk << "Body:\n#{body}" if body.present?
      chunk.join("\n")
    end

    def email_body(msg, limit: BODY_LIMIT)
      return "" unless msg

      plain = msg.body_plain.to_s.strip
      return plain.truncate(limit) if plain.present?

      html = msg.body_html.to_s
      return "" if html.blank?

      # Lightweight strip — same band as extractors; not a full HTML parser.
      html.gsub(/<[^>]+>/, " ").gsub(/\s+/, " ").strip.truncate(limit)
    end

    def graceful_error(error)
      case error
      when Faraday::TimeoutError, Net::OpenTimeout, Net::ReadTimeout
        "timed out talking to the local LLM"
      when Errno::ECONNREFUSED, Errno::EHOSTUNREACH, SocketError
        "local LLM unreachable"
      else
        "try again or check CARNELIAN_INFERENCE_URL"
      end
    end
  end
end
