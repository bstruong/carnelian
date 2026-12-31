# frozen_string_literal: true

module Carnelian
  module Gmail
    class MockClient
      attr_reader :account, :applied_labels_log, :missing_labels, :last_newly_applied_ids
      attr_writer :label_name_by_id, :available_labels, :listed_labels

      def initialize(account = nil)
        @account = account
        @applied_labels_log = []
        @missing_labels = []
        @messages = default_fixtures
      end

      def fetch_messages(limit: 25, query: nil, page_token: nil)
        messages, = fetch_messages_page(limit: limit, query: query, page_token: page_token)
        messages
      end

      def fetch_messages_page(limit: 25, query: nil, page_token: nil)
        offset = page_token.to_i
        slice = @messages.slice(offset, limit) || []
        next_token = (offset + slice.size) < @messages.size ? (offset + slice.size).to_s : nil
        [ slice, next_token ]
      end

      def fetch_full_message(remote_id)
        @messages.find { |m| m[:remote_id] == remote_id }
      end

      def fetch_message(remote_id)
        fetch_full_message(remote_id)
      end

      def fetch_history(start_history_id:, limit: 500)
        {
          messages: @messages.first(limit),
          deleted_ids: [],
          history_id: current_history_id
        }
      end

      def current_history_id
        @messages.sum { |message| message[:remote_id].to_s.bytes.sum }.to_s
      end

      def apply_labels(remote_id:, add_labels: [], remove_labels: [])
        LabelWriteGuard.refuse_modify!(account: account, method_name: "users.messages.modify", remote_id: remote_id, reason: "Carnelian refuses name-based Gmail label writes")

        forbidden = Array(remove_labels).map(&:to_s) & Client::FORBIDDEN_REMOVE_LABELS
        if forbidden.any?
          raise ArgumentError, "Carnelian must not remove Gmail system labels: #{forbidden.join(', ')}"
        end

        protected = Array(remove_labels).map(&:to_s).select { |n| Carnelian::GmailLabels.protected_name?(n) }
        if protected.any?
          raise ArgumentError, "Carnelian must not remove protected labels: #{protected.join(', ')}"
        end

        known = get_labels
        requested = (Array(add_labels) + Array(remove_labels)).map(&:to_s).uniq
        @missing_labels = requested.reject { |name| known.include?(name) || system_label?(name) }
        resolved_add = Array(add_labels).map(&:to_s) - @missing_labels
        resolved_remove = Array(remove_labels).map(&:to_s) - @missing_labels

        @applied_labels_log << {
          remote_id: remote_id,
          add_labels: resolved_add,
          remove_labels: resolved_remove,
          applied_at: Time.current
        }

        # Update message in-memory if present
        msg = @messages.find { |m| m[:remote_id] == remote_id }
        if msg
          current = Array(msg[:remote_labels])
          updated = (current + resolved_add - resolved_remove).uniq
          msg[:remote_labels] = updated
        end

        true
      end

      def apply_label_ids(remote_id:, add_ids: [], remove_ids: [], provenance_ids: [])
        add_ids = Array(add_ids).map(&:to_s).uniq
        remove_ids = Array(remove_ids).map(&:to_s).uniq
        provenance_ids = Array(provenance_ids).map(&:to_s).uniq
        @last_newly_applied_ids = []
        unowned = remove_ids - provenance_ids
        LabelWriteGuard.refuse_modify!(account: account, method_name: "users.messages.modify", remote_id: remote_id, add_ids: add_ids, remove_ids: remove_ids, provenance: provenance_ids, reason: "Carnelian refuses label removal without apply-time provenance: #{unowned.join(', ')}") if unowned.any?

        forbidden = remove_ids & Client::FORBIDDEN_REMOVE_LABELS
        LabelWriteGuard.refuse_modify!(account: account, method_name: "users.messages.modify", remote_id: remote_id, add_ids: add_ids, remove_ids: remove_ids, provenance: provenance_ids, reason: "Carnelian must not remove Gmail system labels: #{forbidden.join(', ')}") if forbidden.any?

        names = list_labels.to_h { |row| [ row[:gmail_label_id], row[:name] ] }
        protected_name = account ? account.method(:protected_label_name?) : Carnelian::GmailLabels.method(:protected_name?)
        protected = remove_ids.select { |id| protected_name.call(names[id]) }
        LabelWriteGuard.refuse_modify!(account: account, method_name: "users.messages.modify", remote_id: remote_id, add_ids: add_ids, remove_ids: remove_ids, provenance: provenance_ids, reason: "Carnelian must not remove protected labels: #{protected.join(', ')}") if protected.any?

        live = live_label_catalog
        LabelWriteGuard.refuse_unknown!((add_ids + remove_ids).reject { |id| live.key?(id) }, account: account, remote_id: remote_id, add_ids: add_ids, remove_ids: remove_ids, provenance: provenance_ids)
        forbidden_system = remove_ids.select { |id| LabelWriteGuard.system_label_id?(id) }
        LabelWriteGuard.refuse_modify!(account: account, method_name: "users.messages.modify", remote_id: remote_id, add_ids: add_ids, remove_ids: remove_ids, provenance: provenance_ids, reason: "Carnelian must not remove Gmail system labels: #{forbidden_system.join(', ')}") if forbidden_system.any?
        LabelWriteGuard.log_call!(account: account, method_name: "users.messages.modify", remote_id: remote_id, add_ids: add_ids, remove_ids: remove_ids, reason: "routing", provenance: provenance_ids)
        @applied_labels_log << { remote_id: remote_id, add_labels: add_ids, remove_labels: remove_ids, applied_at: Time.current }

        msg = @messages.find { |m| m[:remote_id] == remote_id }
        current = msg ? Array(msg[:remote_labels]) : []
        confirmed = (current + add_ids - remove_ids).uniq
        msg[:remote_labels] = confirmed if msg
        @last_newly_applied_ids = add_ids.select { |id| !current.include?(id) && confirmed.include?(id) }
        confirmed
      end

      def archive_inbox!(remote_id:, reason: LabelWriteGuard::USER_ARCHIVE)
        LabelWriteGuard.refuse_unless_user_archive!(reason, account: account, remote_id: remote_id)
        LabelWriteGuard.log_call!(account: account, method_name: "users.messages.modify", remote_id: remote_id,
                                  add_ids: [], remove_ids: [ "INBOX" ], reason: LabelWriteGuard::USER_ARCHIVE,
                                  provenance: [ LabelWriteGuard::USER_ARCHIVE ])
        @applied_labels_log << { remote_id: remote_id, add_labels: [], remove_labels: [ "INBOX" ], applied_at: Time.current }
        msg = @messages.find { |m| m[:remote_id] == remote_id }
        msg[:remote_labels] = Array(msg[:remote_labels]) - [ "INBOX" ] if msg
        true
      end

      def batch_add_inbox(remote_ids)
        Array(remote_ids).each { |remote_id| apply_label_ids(remote_id: remote_id, add_ids: [ "INBOX" ], remove_ids: []) }
        true
      end

      def batch_add_labels(remote_ids, add_labels:)
        LabelWriteGuard.refuse_modify!(account: account, method_name: "users.messages.batchModify", reason: "Carnelian refuses name-based Gmail label writes")
      end

      def live_label_catalog
        catalog = label_name_by_id.transform_keys(&:to_s).transform_values(&:to_s)
        list_labels.each { |row| catalog[row[:gmail_label_id].to_s] = row[:name].to_s }
        catalog
      end

      def delete_label_by_name!(name)
        LabelWriteGuard.refuse!("users.labels.delete", account: account)
      end

      def create_user_label(*)
        LabelWriteGuard.refuse!("users.labels.create", account: account)
      end

      def update_user_label(*)
        LabelWriteGuard.refuse!("users.labels.update", account: account)
      end

      def deleted_labels
        @deleted_labels ||= []
      end

      def get_labels
        @available_labels || default_label_names
      end

      def list_labels
        return Array(@listed_labels) if @listed_labels

        label_name_by_id.filter_map do |id, name|
          next if system_label?(name)

          { gmail_label_id: id.to_s, name: name.to_s }
        end
      end

      # Default IDs mirror live Watchtower catalog shapes (Label_N for user labels).
      def label_name_by_id
        @label_name_by_id ||= {
          "INBOX" => "INBOX",
          "UNREAD" => "UNREAD",
          "Label_1" => "Recruiters",
          "Label_3" => "Applications",
          "Label_4" => "Interviews",
          "Label_8" => "Digests",
          "Label_21" => "Focus",
          "Label_22" => "Ops",
          "Label_23" => "Briefing",
          "Label_24" => "Ignore",
          "Label_25" => "Hold",
          "Label_26" => "People",
          "Label_28" => "Shipping",
          "Label_29" => "Events",
          "Label_31" => "Security",
          "Label_32" => "Receipts"
        }
      end

      def add_fixture(message_hash)
        @messages.unshift(message_hash)
      end

      def reset!
        @applied_labels_log.clear
        @label_name_by_id = nil
        @available_labels = nil
        @listed_labels = nil
        @messages = default_fixtures
      end

      private

      def system_label?(name)
        %w[INBOX UNREAD SENT SPAM STARRED IMPORTANT CATEGORY_PERSONAL CATEGORY_SOCIAL
           CATEGORY_PROMOTIONS CATEGORY_UPDATES CATEGORY_FORUMS].include?(name.to_s)
      end

      def default_label_names
        [
          "INBOX",
          "UNREAD",
          "SENT",
          "Employers",
          "Keep",
          "Keep/Offers-Contracts",
          *Carnelian::GmailLabels::CATEGORIES,
          *Carnelian::GmailLabels::LEGACY,
          "Suspect",
          "Money",
          "Action/P1-Urgent",
          "Action/P2-Pending",
          "Finance/Invoices",
          "Homelab/Alerts"
        ]
      end

      def default_fixtures
        [
          {
            remote_id: "msg-p1-homelab-001",
            thread_id: "thread-homelab-001",
            sender: "homelab-alerts@example.local",
            recipient: "brian@example.com",
            subject: "CRITICAL: lab-node k3s NVMe pool exhausted & GPU PCIe reset",
            snippet: "The lab-node k3s node reported NVMe capacity exhaustion and GPU PCIe bus reset causing jarvis crash loop.",
            body_plain: "CRITICAL ALERT: Node lab-node (10.0.0.10) NVMe storage pool is at 99.8% capacity. GPU PCIe bus reset detected. Deployment jarvis/jarvis has crashed and entered CrashLoopBackOff.",
            body_html: "<p><strong>CRITICAL ALERT:</strong> Node lab-node (10.0.0.10) NVMe storage pool is at 99.8% capacity. GPU PCIe bus reset detected.</p>",
            received_at: 10.minutes.ago,
            raw_headers: {
              "From" => "homelab-alerts@example.local",
              "Subject" => "CRITICAL: lab-node k3s NVMe pool exhausted & GPU PCIe reset",
              "Received-SPF" => "pass (example.local: domain of homelab-alerts@example.local designates 10.0.0.10 as permitted sender)",
              "DKIM-Signature" => "v=1; a=rsa-sha256; d=example.local;"
            },
            remote_labels: ["INBOX", "UNREAD"]
          },
          {
            remote_id: "msg-phishing-sec-002",
            thread_id: "thread-phishing-sec-002",
            sender: "security@micros0ft-auth-verify.com",
            recipient: "brian@example.com",
            subject: "URGENT: Microsoft 365 Account Suspension within 24 Hours",
            snippet: "Your Microsoft corporate account has been flagged for abnormal sign-in activity. Immediate re-authentication required.",
            body_plain: "Your Microsoft corporate account has been flagged for abnormal sign-in activity. Please verify your credentials immediately at https://micros0ft-auth-verify.com/login to prevent permanent account suspension.",
            body_html: "<p>Your Microsoft account requires re-authentication. Click here to verify: <a href=\"https://micros0ft-auth-verify.com/login\">https://login.microsoftonline.com</a></p>",
            received_at: 25.minutes.ago,
            raw_headers: {
              "From" => "Microsoft Security <security@micros0ft-auth-verify.com>",
              "Reply-To" => "support-desk@credential-update-portal.ru",
              "Received-SPF" => "fail (protection.outlook.com: 185.220.101.44 is not allowed to send from micros0ft-auth-verify.com)",
              "DKIM-Signature" => "v=1; d=micros0ft-auth-verify.com; (verification failed)"
            },
            remote_labels: ["INBOX", "UNREAD"]
          },
          {
            remote_id: "msg-invoice-fin-003",
            thread_id: "thread-invoice-fin-003",
            sender: "billing@acmecorp.io",
            recipient: "brian@example.com",
            subject: "Paid Receipt: Invoice #INV-9821 for October Hosting",
            snippet: "Thank you for your payment. Your receipt for Invoice #INV-9821 ($149.00 USD) is attached.",
            body_plain: "Hello Brian, thank you for your payment of $149.00 USD for your monthly homelab hosting and compute subscription. Invoice #INV-9821 is marked as PAID.",
            body_html: "<p>Hello Brian,<br>Your invoice #INV-9821 has been paid in full.</p>",
            received_at: 1.hour.ago,
            raw_headers: {
              "From" => "billing@acmecorp.io",
              "Received-SPF" => "pass",
              "DKIM-Signature" => "v=1; d=acmecorp.io;"
            },
            remote_labels: ["INBOX", "UNREAD"]
          },
          {
            remote_id: "msg-thread-collab-004",
            thread_id: "thread-cutover-004",
            sender: "elena.rostova@acmepartner.com",
            recipient: "brian@example.com",
            subject: "Re: Q4 Homelab & Client Cutover Runbook Sign-Off",
            snippet: "I will finalize the Postgres 17 logical replication rollback runbook by tomorrow (Oct 18). Marcus, can you lock the k3s NetworkPolicy?",
            body_plain: "Team, here is where we stand:\n1. Elena Rostova: Finalize Postgres 17 replication rollback runbook by 2026-10-18.\n2. Marcus Vance: Apply k3s NetworkPolicy egress lock for namespace alpha by 2026-10-18.\n3. Devon Brooks: Run billing webhook replay load test by 2026-10-20.\nStaging TLS certificate setup is already complete.",
            body_html: "<p>Team, here is where we stand on deliverables...</p>",
            received_at: 2.hours.ago,
            raw_headers: {
              "From" => "elena.rostova@acmepartner.com",
              "Received-SPF" => "pass",
              "DKIM-Signature" => "v=1; d=acmepartner.com;"
            },
            remote_labels: ["INBOX", "UNREAD"]
          },
          {
            remote_id: "msg-newsletter-promo-005",
            thread_id: "thread-promo-005",
            sender: "deals-promo@backlinks-booster.biz",
            recipient: "brian@example.com",
            subject: "EXCLUSIVE OFFER: Claim 50,000 free backlinks today only!",
            snippet: "Boost your search domain rating by 300% in 48 hours with our automated backlink booster platform.",
            body_plain: "Special promotion for developers! Click here to activate your free marketing trial. To unsubscribe, click the link below.",
            body_html: "<p>Special promotion for developers!</p>",
            received_at: 3.hours.ago,
            raw_headers: {
              "From" => "deals-promo@backlinks-booster.biz",
              "List-Unsubscribe" => "<mailto:unsub@backlinks-booster.biz>"
            },
            remote_labels: ["INBOX", "UNREAD"]
          }
        ]
      end
    end
  end
end
