# frozen_string_literal: true

require "google/apis/gmail_v1"
require "googleauth"
require "json"

module Carnelian
  class LabelAuditService
    attr_reader :account, :inference_client, :model

    def initialize(account, model: "gemma4-12b", inference_url: "http://localhost:8080/v1")
      @account = account
      @model = model
      @inference_client = Carnelian::Inference::Client.new(base_url: inference_url, timeout: 60)
    end

    def audit(limit: 50, query: "after:2025/12/31")
      t_start = Process.clock_gettime(Process::CLOCK_MONOTONIC)

      # 1. Fetch labels mapping
      service = account_gmail_service
      raw_labels = service.list_user_labels("me").labels || []
      label_map = raw_labels.each_with_object({}) { |l, h| h[l.id] = l.name }

      # 2. Fetch messages
      t_fetch_start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      puts "Fetching emails for query '#{query}'..."
      message_stubs = []
      page_token = nil
      loop do
        batch_size = limit ? [limit - message_stubs.size, 100].min : 100
        break if batch_size <= 0

        list_res = service.list_user_messages("me", q: query, max_results: batch_size, page_token: page_token)
        message_stubs.concat(list_res.messages || [])
        page_token = list_res.next_page_token
        break if page_token.blank? || (limit && message_stubs.size >= limit)
      end

      fetched_emails = []
      message_stubs.each_with_index do |stub, idx|
        msg = service.get_user_message("me", stub.id, format: "full")
        headers = {}
        (msg.payload&.headers || []).each { |h| headers[h.name] = h.value }

        snippet = msg.snippet.to_s.truncate(300)
        human_labels = (msg.label_ids || []).map { |id| label_map[id] || id }

        fetched_emails << {
          id: msg.id,
          date: (headers["Date"] || "2026").truncate(30),
          sender: (headers["From"] || "unknown").truncate(60),
          subject: (headers["Subject"] || "(No Subject)").truncate(100),
          snippet: snippet,
          existing_labels: human_labels
        }
        print "." if (idx + 1) % 10 == 0
      end
      puts "\nFetched #{fetched_emails.size} emails."
      t_fetch_end = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      fetch_duration = t_fetch_end - t_fetch_start

      # 3. Homelab Gemma 4 Inference: PII Stripping + Label Audit
      t_infer_start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      puts "Running homelab inference on #{@model} (PII stripping & label audit)..."

      audited_items = []
      available_labels = label_map.values.select { |name| !name.start_with?("CATEGORY_", "[Imap]", "@Sane") }

      fetched_emails.each_with_index do |email, idx|
        prompt = <<~PROMPT
          You are a privacy-preserving email audit engine running on local hardware.

          TASK:
          1. STRIP ALL PII:
             - Replace real human names with [NAME]
             - Replace phone numbers with [PHONE]
             - Replace physical street addresses with [ADDRESS]
             - Replace bank/card/account IDs with [ACCT]
             - For senders, preserve domain only (e.g., 'orders@amazon.com' -> 'service@amazon.com', 'John Doe <john@gmail.com>' -> '[NAME]@gmail.com').
          2. AUDIT LABELING:
             - Evaluate existing labels: #{email[:existing_labels].inspect}
             - Choose the best target label from known hierarchy: #{available_labels.inspect}
             - Or suggest a consolidation/cleanup action.
          3. TOPIC CLUSTER: Short 2-3 word cluster name.

          INPUT EMAIL:
          Subject: #{email[:subject]}
          Sender: #{email[:sender]}
          Date: #{email[:date]}
          Snippet: #{email[:snippet]}

          RETURN STRICT JSON ONLY:
          {
            "id": "#{email[:id]}",
            "clean_subject": "...",
            "clean_sender": "...",
            "clean_snippet": "...",
            "topic_cluster": "...",
            "current_labels": #{email[:existing_labels].to_json},
            "suggested_label": "...",
            "confidence": 0.95,
            "audit_recommendation": "keep_current | reclassify | consolidate | cleanup"
          }
        PROMPT

        begin
          res = @inference_client.chat_completion(
            model: @model,
            messages: [{ role: "user", content: prompt }],
            json_mode: true,
            max_tokens: 250
          )
          audited_items << res
        rescue StandardError => e
          puts "\n[Inference Error on #{email[:id]}]: #{e.message}"
        end

        print "#" if (idx + 1) % 5 == 0
      end
      puts "\nCompleted inference for #{audited_items.size} emails."
      t_infer_end = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      infer_duration = t_infer_end - t_infer_start

      t_end = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      total_duration = t_end - t_start

      {
        account_email: account.email,
        model: @model,
        total_emails_audited: audited_items.size,
        timing: {
          fetch_duration_sec: fetch_duration.round(2),
          infer_duration_sec: infer_duration.round(2),
          total_duration_sec: total_duration.round(2),
          emails_per_second: (audited_items.size / [infer_duration, 0.001].max).round(2),
          seconds_per_email: (infer_duration / [audited_items.size, 1].max).round(2)
        },
        audited_items: audited_items,
        label_hierarchy_audit: analyze_taxonomy(audited_items, label_map.values)
      }
    end

    private

    def account_gmail_service
      service = Google::Apis::GmailV1::GmailService.new
      client = Signet::OAuth2::Client.new(
        token_credential_uri: "https://oauth2.googleapis.com/token",
        client_id: Rails.application.credentials.dig(:google, :client_id),
        client_secret: Rails.application.credentials.dig(:google, :client_secret),
        refresh_token: account.refresh_token
      )
      client.refresh!
      service.authorization = client
      Carnelian::Gmail::LabelWriteGuard::Service.new(service, account)
    end

    def analyze_taxonomy(items, all_labels)
      clusters = Hash.new(0)
      reclassifications = 0
      cleanups = 0

      items.each do |item|
        clusters[item["topic_cluster"]] += 1
        rec = item["audit_recommendation"]
        reclassifications += 1 if rec == "reclassify" || rec == "consolidate"
        cleanups += 1 if rec == "cleanup"
      end

      {
        total_unique_clusters: clusters.keys.size,
        top_clusters: clusters.sort_by { |_, v| -v }.first(10).to_h,
        suggested_reclassifications: reclassifications,
        candidate_cleanups: cleanups
      }
    end
  end
end
