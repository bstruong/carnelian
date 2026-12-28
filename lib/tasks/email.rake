# frozen_string_literal: true

require "socket"
require "uri"
require "json"
require "google/apis/gmail_v1"
require "googleauth"

namespace :email do
  desc "Connect a Gmail account via Google Cloud OAuth2 desktop flow"
  task connect_account: :environment do
    puts "\n" + ("=" * 60)
    puts "  PROJECT CARNELIAN - GOOGLE OAUTH2 ACCOUNT ONBOARDING"
    puts ("=" * 60) + "\n"

    # Step 1: Ensure Client ID and Client Secret are available
    client_id = Rails.application.credentials.dig(:google, :client_id) || ENV["GOOGLE_CLIENT_ID"]
    client_secret = Rails.application.credentials.dig(:google, :client_secret) || ENV["GOOGLE_CLIENT_SECRET"]

    if client_id.blank? || client_secret.blank?
      downloaded_json = Dir.glob(File.expand_path("~/Downloads/client_secret*.json")).first
      if downloaded_json && File.exist?(downloaded_json)
        puts "Found credentials in #{downloaded_json}"
        data = JSON.parse(File.read(downloaded_json))["installed"] || JSON.parse(File.read(downloaded_json))["web"]
        client_id = data["client_id"]
        client_secret = data["client_secret"]
      else
        print "Enter Google Client ID: "
        client_id = $stdin.gets.strip
        print "Enter Google Client Secret: "
        client_secret = $stdin.gets.strip
      end

      # Persist to encrypted credentials
      enc_config = Rails.application.encrypted("config/credentials.yml.enc")
      current = YAML.safe_load(enc_config.read) || {}
      current["google"] = { "client_id" => client_id, "client_secret" => client_secret }
      enc_config.write(current.to_yaml)
      puts "Saved Google OAuth credentials to config/credentials.yml.enc\n"
    end

    port = 8085
    redirect_uri = "http://localhost:#{port}/oauth2callback"

    client = Signet::OAuth2::Client.new(
      authorization_uri: "https://accounts.google.com/o/oauth2/v2/auth",
      token_credential_uri: "https://oauth2.googleapis.com/token",
      client_id: client_id,
      client_secret: client_secret,
      scope: [
        "https://www.googleapis.com/auth/gmail.readonly",
        "https://www.googleapis.com/auth/gmail.labels",
        "https://www.googleapis.com/auth/gmail.modify"
      ],
      redirect_uri: redirect_uri,
      additional_parameters: { prompt: "consent", access_type: "offline" }
    )

    auth_url = client.authorization_uri.to_s

    puts "Please open the following authorization URL in your browser:"
    puts "\n  #{auth_url}\n\n"

    server = nil
    begin
      server = TCPServer.new("127.0.0.1", port)
    rescue Errno::EADDRINUSE
      puts "[Warning] Port #{port} is currently in use. Falling back to manual code entry."
    end

    auth_code = nil

    if server
      puts "Listening for browser authorization on http://localhost:#{port}..."
      puts "(Leave this running while you authorize in the browser, or paste the redirect URL / code below)\n"

      # Run server listener in a thread
      server_thread = Thread.new do
        begin
          while (session = server.accept)
            request_line = session.gets
            if request_line =~ %r{GET /(?:oauth2callback|\?)(\S+)}
              query_string = Regexp.last_match(1).sub(/^\?/, "")
              params = URI.decode_www_form(query_string).to_h
              auth_code = params["code"]

              html = <<~HTML
                <!DOCTYPE html>
                <html>
                <head>
                  <meta charset="utf-8">
                  <title>Project Carnelian Connected</title>
                  <style>
                    body { font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif; background: #0f172a; color: #f8fafc; display: flex; align-items: center; justify-content: center; height: 100vh; margin: 0; }
                    .card { background: #1e293b; border: 1px solid #334155; padding: 2.5rem; border-radius: 16px; box-shadow: 0 10px 25px -5px rgba(0,0,0,0.5); text-align: center; max-width: 480px; }
                    h1 { color: #38bdf8; margin-top: 0; font-size: 1.5rem; }
                    p { color: #94a3b8; line-height: 1.5; }
                    .badge { display: inline-block; background: #0284c7; color: white; padding: 0.25rem 0.75rem; border-radius: 9999px; font-size: 0.875rem; font-weight: 600; margin-top: 1rem; }
                  </style>
                </head>
                <body>
                  <div class="card">
                    <h1>Authentication Successful</h1>
                    <p>Project Carnelian has successfully connected to your Google account.</p>
                    <p>You can close this tab and return to your terminal.</p>
                    <div class="badge">Connected</div>
                  </div>
                </body>
                </html>
              HTML

              session.print "HTTP/1.1 200 OK\r\n"
              session.print "Content-Type: text/html\r\n"
              session.print "Content-Length: #{html.bytesize}\r\n"
              session.print "Connection: close\r\n\r\n"
              session.print html
              session.close
              break
            else
              session.print "HTTP/1.1 404 Not Found\r\nConnection: close\r\n\r\n"
              session.close
            end
          end
        rescue StandardError => e
          # Ignore closed sockets
        end
      end

      # Non-blocking check with stdin input fallback
      start_time = Time.now
      while auth_code.nil?
        if IO.select([$stdin], nil, nil, 0.5)
          input = $stdin.gets&.strip
          if input.present?
            if input.include?("code=")
              auth_code = URI.decode_www_form(URI.parse(input).query || input).to_h["code"]
            else
              auth_code = input
            end
            break
          end
        end

        break if auth_code.present?

        # Timeout after 30 minutes
        if Time.now - start_time > 1800
          puts "\n[Timeout] Authorization wait timed out."
          break
        end
      end

      server.close rescue nil
      server_thread.kill rescue nil
    else
      print "Enter the authorization code from Google: "
      auth_code = $stdin.gets&.strip
    end

    if auth_code.blank?
      puts "Error: No authorization code received. Aborting."
      exit 1
    end

    puts "\nExchanging authorization code for tokens..."
    client.code = auth_code
    client.fetch_access_token!

    # Identify user email via Gmail API
    service = Google::Apis::GmailV1::GmailService.new
    service.authorization = client
    profile = service.get_user_profile("me")
    email = profile.email_address

    puts "Authenticated email address: #{email}"

    print "Enter a friendly name for this account [#{email}]: "
    account_name = $stdin.gets&.strip
    account_name = email if account_name.blank?

    account = EmailAccount.find_or_initialize_by(email: email)
    account.name = account_name
    account.provider = "gmail"
    account.active = true
    account.access_token = client.access_token
    account.refresh_token = client.refresh_token
    account.token_expires_at = client.expires_at
    account.client_id = client_id
    account.client_secret = client_secret
    account.save!

    puts "\n" + ("=" * 60)
    puts "  ACCOUNT SUCCESSFULLY PROVISIONED & ENCRYPTED"
    puts ("=" * 60)
    puts "  Account ID:   #{account.id}"
    puts "  Name:         #{account.name}"
    puts "  Email:        #{account.email}"
    puts "  Status:       Active"
    puts "  Token Expiry: #{account.token_expires_at}"
    puts "  Tokens:       Encrypted at rest with Rails Active Record Encryption"
    puts ("=" * 60) + "\n"

    # Test label access
    labels = service.list_user_labels("me").labels || []
    system_labels = labels.select { |l| l.type == "system" }.map(&:name)
    user_labels = labels.select { |l| l.type == "user" }.map(&:name)

    puts "Verified Gmail API connectivity:"
    puts "  Total labels:  #{labels.size}"
    puts "  User labels:   #{user_labels.empty? ? '(none yet)' : user_labels.join(', ')}"
    puts "\nRun `bin/rails email:sync[#{account.id}]` or start the web server to begin triaging!"
  end

  desc "List synced Gmail labels and category mappings for an account"
  task :list_gmail_labels, [ :identifier ] => :environment do |_t, args|
    account = EmailAccount.find_by(id: args[:identifier]) || EmailAccount.find_by(email: args[:identifier])
    abort "No email account found." unless account

    Carnelian::LabelInventorySync.new(account).sync!
    puts "Synced labels for account #{account.id}:"
    account.gmail_labels.order(:name).each { |label| puts "  #{label.gmail_label_id}\t#{label.name}" }
    puts "Category mappings:"
    account.category_label_mappings.order(:internal_category).each do |mapping|
      puts "  #{mapping.internal_category}\t#{mapping.gmail_label_id || 'NULL'}"
    end
  end

  desc "Map an internal category to an existing Gmail label_id (or clear with blank id)"
  task :map_category_label, [ :identifier, :category, :gmail_label_id ] => :environment do |_t, args|
    account = EmailAccount.find_by(id: args[:identifier]) || EmailAccount.find_by(email: args[:identifier])
    abort "No email account found." unless account

    mapping = account.map_category_label!(args[:category], args[:gmail_label_id])
    puts "#{mapping.internal_category} -> #{mapping.gmail_label_id || 'NULL'}"
  end

  desc "Suggest category label_ids from current inventory names without writing mappings"
  task :suggest_category_labels, [ :identifier ] => :environment do |_t, args|
    account = EmailAccount.find_by(id: args[:identifier]) || EmailAccount.find_by(email: args[:identifier])
    abort "No email account found." unless account

    Carnelian::LabelInventorySync.new(account).sync!
    account.suggested_category_labels.each { |category, label_id| puts "#{category}\t#{label_id}" }
  end

  desc "List all registered email accounts in Carnelian"
  task list_accounts: :environment do
    accounts = EmailAccount.order(:id)
    if accounts.empty?
      puts "No accounts registered yet. Run `bin/rails email:connect_account` to add one."
      next
    end

    puts "\n" + ("=" * 70)
    puts format("%-4s %-20s %-28s %-8s %s", "ID", "Name", "Email", "Status", "Messages")
    puts ("=" * 70)
    accounts.each do |acc|
      status = acc.active? ? "ACTIVE" : "PAUSED"
      count = acc.email_messages.count
      puts format("%-4d %-20s %-28s %-8s %d", acc.id, acc.name.truncate(20), acc.email.truncate(28), status, count)
    end
    puts ("=" * 70) + "\n"
  end

  desc "Dry-run INBOX restore for left_inbox=true (excludes Google security senders). No APPLY."
  task :inbox_restore_dry_run, [ :identifier ] => :environment do |_t, args|
    id_or_email = args[:identifier]
    account = if id_or_email.present?
      EmailAccount.find_by(id: id_or_email) || EmailAccount.find_by(email: id_or_email)
    else
      EmailAccount.active.order(:id).first
    end
    abort "No email account found." unless account

    result = Carnelian::InboxRestoreService.new(account).dry_run!
    puts "INBOX restore dry-run for account ##{account.id}"
    puts "  candidates: #{result.candidate_count}"
    puts "  excluded_google_security: #{result.excluded_google_security_count}"
    puts "  already_inbox: #{result.already_inbox_count}"
    puts "  sample_remote_ids: #{result.sample_remote_ids.join(', ')}"
    puts "  artifact: #{result.artifact_path}"
  end

  desc "APPLY INBOX restore (INBOX add only). Requires CONFIRM=restore. bin/rails \"email:inbox_restore_apply[account]\""
  task :inbox_restore_apply, [ :identifier ] => :environment do |_t, args|
    abort "Refusing APPLY without CONFIRM=restore" unless ENV["CONFIRM"].to_s == Carnelian::InboxRestoreService::CONFIRM_TOKEN

    id_or_email = args[:identifier]
    account = if id_or_email.present?
      EmailAccount.find_by(id: id_or_email) || EmailAccount.find_by(email: id_or_email)
    else
      EmailAccount.active.order(:id).first
    end
    abort "No email account found." unless account

    result = Carnelian::InboxRestoreService.new(account).apply!(confirm: ENV["CONFIRM"])
    puts "INBOX restore APPLY for account ##{account.id}"
    puts "  candidates: #{result.candidate_count}"
    puts "  excluded_google_security: #{result.excluded_google_security_count}"
    puts "  already_inbox: #{result.already_inbox_count}"
    puts "  restored: #{result.restored_count}"
    puts "  failed: #{result.failed_count}"
    puts "  artifact: #{result.artifact_path}"
  end

  def resolve_email_account!(identifier)
    account = if identifier.present?
      EmailAccount.find_by(id: identifier) || EmailAccount.find_by(email: identifier)
    else
      EmailAccount.active.order(:id).first
    end
    abort "No email account found." unless account
    account
  end

  desc "Dry-run legacy label remapping (8 labels). No Gmail mutations."
  task :legacy_relabel_dry_run, [ :identifier ] => :environment do |_t, args|
    account = resolve_email_account!(args[:identifier])
    result = Carnelian::LegacyRelabelService.new(account).dry_run!
    puts "Legacy relabel dry-run account ##{account.id}"
    result.per_label.each { |k, v| puts "  #{k}: #{v}" }
    puts "  artifact: #{result.artifact_path}"
  end

  desc "APPLY legacy relabel (ADD-only). Requires CONFIRM=relabel."
  task :legacy_relabel_apply, [ :identifier ] => :environment do |_t, args|
    abort "Refusing APPLY without CONFIRM=relabel" unless ENV["CONFIRM"].to_s == Carnelian::LegacyRelabelService::CONFIRM_TOKEN
    account = resolve_email_account!(args[:identifier])
    result = Carnelian::LegacyRelabelService.new(account).apply!(confirm: ENV["CONFIRM"])
    puts "Legacy relabel APPLY account ##{account.id}"
    puts "  added: #{result.added_count} skipped: #{result.skipped_count} failed: #{result.failed_count}"
    puts "  artifact: #{result.artifact_path}"
  end

  desc "Verify legacy→flat mappings satisfied (Briefing⇒Digests). Exit 1 on gaps."
  task :legacy_relabel_verify, [ :identifier ] => :environment do |_t, args|
    account = resolve_email_account!(args[:identifier])
    result = Carnelian::LegacyRelabelService.new(account).verify!
    puts "Legacy relabel verify account ##{account.id}"
    puts "  unmapped_required: #{result.unmapped_required_count}"
    puts "  ok: #{result.ok}"
    puts "  artifact: #{result.artifact_path}"
    abort "Verification FAILED — unmapped_required=#{result.unmapped_required_count}" unless result.ok
  end

  desc "Dry-run legacy label emptiness counts (8 allowlisted). No Gmail mutations."
  task :legacy_label_delete_dry_run, [ :identifier ] => :environment do |_t, args|
    account = resolve_email_account!(args[:identifier])
    result = Carnelian::LegacyLabelDeleteService.new(account).dry_run!
    puts "Legacy label delete dry-run account ##{account.id}"
    puts "  empty: #{result.empty_labels.join(', ')}"
    puts "  nonempty: #{result.nonempty_labels.join(', ')}"
    puts "  artifact: #{result.artifact_path}"
  end

  desc "DELETE 8 legacy Gmail labels. Requires CONFIRM=DELETE_LEGACY and passing verify."
  task :legacy_label_delete_apply, [ :identifier ] => :environment do |_t, args|
    abort "Refusing DELETE without CONFIRM=DELETE_LEGACY" unless ENV["CONFIRM"].to_s == Carnelian::LegacyLabelDeleteService::CONFIRM_TOKEN
    account = resolve_email_account!(args[:identifier])
    result = Carnelian::LegacyLabelDeleteService.new(account).delete!(confirm: ENV["CONFIRM"])
    puts "Legacy label DELETE account ##{account.id}"
    puts "  deleted: #{result.deleted.join(', ')}"
    puts "  failed: #{result.failed.join(', ')}"
    puts "  ok: #{result.ok}"
    puts "  artifact: #{result.artifact_path}"
    abort "Legacy label DELETE had failures" unless result.ok
  end

  desc "Sync messages for an account: bin/rails email:sync[account_id_or_email,limit]"
  task :sync, [ :identifier, :limit ] => :environment do |_t, args|
    id_or_email = args[:identifier]
    limit = (args[:limit] || 25).to_i

    account = if id_or_email.present?
      EmailAccount.find_by(id: id_or_email) || EmailAccount.find_by(email: id_or_email)
    else
      EmailAccount.active.first
    end

    if account.nil?
      puts "Account '#{id_or_email}' not found. Registered accounts:"
      Rake::Task["email:list_accounts"].invoke
      next
    end

    puts "Syncing up to #{limit} messages for #{account.name} (#{account.email})..."
    messages = account.sync!(limit: limit)
    triage_count = triage_candidates!(account, messages)
    puts "Synced #{messages.size} messages (#{triage_count} triaged)."
  end

  desc "Backfill recent mail for training: bin/rails email:backfill[account_id_or_email,limit,query]"
  task :backfill, [ :identifier, :limit, :query ] => :environment do |_t, args|
    limit = (args[:limit] || 150).to_i
    query = args[:query].presence || "newer_than:90d"
    accounts =
      if args[:identifier].present?
        account = EmailAccount.find_by(id: args[:identifier]) || EmailAccount.find_by(email: args[:identifier])
        if account.nil?
          puts "Account '#{args[:identifier]}' not found."
          next
        end
        [ account ]
      else
        EmailAccount.active.order(:id).to_a
      end

    accounts.each do |account|
      puts "Backfilling up to #{limit} messages for #{account.name} (#{account.email}) query=#{query.inspect}..."
      messages = account.sync!(limit: limit, query: query, full: true)
      triage_count = triage_candidates!(account, messages)
      process_count = account.triage_records.processing_queue.count
      puts "  synced=#{messages.size} triaged=#{triage_count} process_queue=#{process_count}"
    end
  end

  desc "Date-range Gmail backfill (paged, resumable): bin/rails \"email:backfill_range[account_id_or_email,YYYY-MM-DD,YYYY-MM-DD]\". Omit end date for open-ended. Set CARNELIAN_BACKFILL_INLINE=1 to run in-process."
  task :backfill_range, [ :identifier, :start_on, :end_on ] => :environment do |_t, args|
    start_on =
      begin
        Date.parse(args[:start_on].to_s)
      rescue ArgumentError, TypeError
        nil
      end
    if start_on.blank?
      puts "Usage: bin/rails \"email:backfill_range[account_id_or_email_or_all,YYYY-MM-DD,YYYY-MM-DD]\""
      next
    end

    end_on =
      if args[:end_on].present?
        begin
          Date.parse(args[:end_on].to_s)
        rescue ArgumentError, TypeError
          puts "Invalid end date #{args[:end_on].inspect}"
          next
        end
      end

    accounts =
      if args[:identifier].blank? || args[:identifier] == "all"
        EmailAccount.active.order(:id).to_a
      else
        account = EmailAccount.find_by(id: args[:identifier]) || EmailAccount.find_by(email: args[:identifier])
        if account.nil?
          puts "Account '#{args[:identifier]}' not found."
          next
        end
        [ account ]
      end

    if accounts.empty?
      puts "No active accounts to backfill."
      next
    end

    inline = ENV["CARNELIAN_BACKFILL_INLINE"] == "1"
    begin
      created = Carnelian::GmailBackfillService.enqueue!(
        accounts: accounts,
        start_on: start_on,
        end_on: end_on,
        schedule: !inline
      )
    rescue ArgumentError => e
      puts "Refusing backfill: #{e.message}"
      next
    end

    if inline
      created.each do |backfill|
        puts "Running inline backfill ##{backfill.id} for #{backfill.email_account.email} query=#{backfill.gmail_query.inspect}..."
        loop do
          result = Carnelian::GmailBackfillService.new(backfill.reload).run_pages!
          puts "  #{backfill.reload.summary_line} status=#{backfill.status}"
          break if result == :done || backfill.status == GmailBackfill::STATUS_FAILED
        end
      end
    else
      puts "Enqueued #{created.size} GmailBackfillJob(s) for #{start_on}..#{end_on || "open"}."
      created.each { |b| puts "  ##{b.id} #{b.email_account.email} query=#{b.gmail_query}" }
    end
  end

  desc "Run Gemma 4 homelab audit on emails with PII stripping & timing: bin/rails email:audit_2026[account_id_or_email,limit,model,query]"
  task :audit_2026, [ :identifier, :limit, :model, :query ] => :environment do |_t, args|
    id_or_email = args[:identifier]
    if id_or_email.blank?
      puts "Usage: bin/rails email:audit_2026[account_id_or_email,limit,model,query]"
      next
    end
    limit = args[:limit].present? ? args[:limit].to_i : nil
    model = args[:model] || "gemma4-e4b"
    query = args[:query] || "after:2026/09/30 before:2026/11/01"

    account = EmailAccount.find_by(id: id_or_email) || EmailAccount.find_by(email: id_or_email)
    if account.nil?
      puts "Account '#{id_or_email}' not found."
      next
    end

    puts "\n" + ("=" * 70)
    puts "  PROJECT CARNELIAN - OCTOBER 2026 EMAIL & TAXONOMY HOMELAB AUDIT"
    puts "  Account: #{account.email} | Target Model: #{model} | Query: #{query}"
    puts ("=" * 70) + "\n"

    service = Carnelian::LabelAuditService.new(account, model: model)
    result = service.audit(limit: limit, query: query)

    # Generate Markdown Report
    artifact_dir = ENV.fetch("CARNELIAN_ARTIFACT_DIR", Rails.root.join("tmp/carnelian-artifacts").to_s)
    FileUtils.mkdir_p(artifact_dir)
    report_file = File.join(artifact_dir, "audit_report_october_2026.md")

    timing = result[:timing]
    sec_per_email = timing[:seconds_per_email]

    report = <<~MARKDOWN
      # Project Carnelian — October 2026 Email Audit & Benchmark Report
      **Target Account:** `#{result[:account_email]}`#{'  '}
      **Inference:** local OpenAI-compatible endpoint#{'  '}
      **Model:** `#{result[:model]}`#{'  '}
      **Scope:** October 2026 Emails (`#{query}`)#{'  '}
      **Emails Audited:** #{result[:total_emails_audited]}#{'  '}

      ---

      ## 1. Executive Performance & Timing Metrics
      > [!IMPORTANT]
      > This audit measures exact local wall-clock latency for Gmail API extraction, PII neutralization, and neural taxonomy evaluation.

      | Metric | Measured Value |
      | :--- | :--- |
      | **Gmail API Retrieval Time** | `#{timing[:fetch_duration_sec]}s` |
      | **Homelab Gemma 4 Inference Time** | `#{timing[:infer_duration_sec]}s` |
      | **Total Execution Time** | `#{timing[:total_duration_sec]}s` |
      | **Inference Throughput** | `#{timing[:emails_per_second]} emails/sec` |
      | **Latency Per Email** | `#{sec_per_email}s / email` |

      ### Future Audit Duration Projections
      Based on the calibrated rate of **#{sec_per_email}s per email**:

      | Dataset Volume | Estimated Time | Feasible Mode |
      | :--- | :--- | :--- |
      | **100 Emails** (Weekly Batch) | `~#{(100 * sec_per_email / 60.0).round(1)} minutes` | Interactive CLI / PWA Sync |
      | **500 Emails** (Monthly Catch-Up) | `~#{(500 * sec_per_email / 60.0).round(1)} minutes` | Background SolidQueue Job |
      | **1,495 Emails** (Entire 2026 Year-to-Date) | `~#{(1495 * sec_per_email / 60.0).round(1)} minutes` | Scheduled Overnight / Background Pass |

      ---

      ## 2. Label Hierarchy & Taxonomy Health
      - **Unique Topic Clusters Identified:** #{result[:label_hierarchy_audit][:total_unique_clusters]}
      - **Recommended Reclassifications / Consolidations:** #{result[:label_hierarchy_audit][:suggested_reclassifications]}
      - **Cleanup Candidates Identified:** #{result[:label_hierarchy_audit][:candidate_cleanups]}

      ### Top Topic Clusters:
      #{result[:label_hierarchy_audit][:top_clusters].map { |c, n| "- **#{c}**: #{n} messages" }.join("\n")}

      ---

      ## 3. PII-Stripped Email Audit Ledger (Sample)
      All real names, phone numbers, street addresses, and account numbers were replaced with generic privacy tokens (`[NAME]`, `[PHONE]`, `[ADDRESS]`, `[ACCT]`).

      | Clean Subject | Clean Sender | Suggested Label | Topic Cluster | Action |
      | :--- | :--- | :--- | :--- | :--- |
      #{result[:audited_items].map do |item|
        "| `#{item["clean_subject"].to_s.truncate(35)}` | `#{item["clean_sender"].to_s.truncate(25)}` | `#{item["suggested_label"]}` | #{item["topic_cluster"]} | #{item["audit_recommendation"]} |"
      end.join("\n")}

      ---
      *Generated autonomously by Project Carnelian on local homelab inference topology.*
    MARKDOWN

    File.write(report_file, report)
    puts "\nReport generated at #{report_file}"
    puts ("=" * 70)
    puts "  AUDIT COMPLETE: #{result[:total_emails_audited]} emails audited in #{timing[:total_duration_sec]}s (#{timing[:emails_per_second]} emails/sec)"
    puts ("=" * 70) + "\n"
  end

  desc "Extract 2026 SWE recruiter emails into a Google Sheets-ready CSV: bin/rails email:export_swe_recruiters[account_id_or_email]"
  task :export_swe_recruiters, [ :identifier, :model ] => :environment do |_t, args|
    require "csv"

    id_or_email = args[:identifier]
    if id_or_email.blank?
      puts "Usage: bin/rails email:export_swe_recruiters[account_id_or_email]"
      next
    end
    model = args[:model] || "gemma4-e4b"

    account = EmailAccount.find_by(id: id_or_email) || EmailAccount.find_by(email: id_or_email)
    if account.nil?
      puts "Account '#{id_or_email}' not found."
      next
    end

    puts "\n" + ("=" * 70)
    puts "  PROJECT CARNELIAN - 2026 SWE RECRUITER SPREADSHEET EXPORT"
    puts "  Account: #{account.email} | Inference Model: #{model}"
    puts ("=" * 70) + "\n"

    service = Google::Apis::GmailV1::GmailService.new
    client = Signet::OAuth2::Client.new(
      token_credential_uri: "https://oauth2.googleapis.com/token",
      client_id: Rails.application.credentials.dig(:google, :client_id),
      client_secret: Rails.application.credentials.dig(:google, :client_secret),
      refresh_token: account.refresh_token
    )
    client.refresh!
    service.authorization = client

    # Locate all SWE and Recruitment labels
    raw_labels = service.list_user_labels("me").labels || []
    swe_labels = raw_labels.select { |l| l.name =~ /SWE|Recruit/i }
    label_map = raw_labels.each_with_object({}) { |l, h| h[l.id] = l.name }

    puts "Scanning labels: #{swe_labels.map(&:name).join(', ')}"

    message_ids = []
    swe_labels.each do |lbl|
      res = service.list_user_messages("me", label_ids: [lbl.id], q: "after:2025/12/31", max_results: 100)
      message_ids.concat((res.messages || []).map(&:id))
    end
    message_ids.uniq!

    puts "Found #{message_ids.size} unique recruiter outreach messages from 2026.\n"
    if message_ids.empty?
      puts "No messages found."
      next
    end

    inference = Carnelian::Inference::Client.new(base_url: "http://localhost:8080/v1", timeout: 60)
    rows = []

    puts "Parsing opportunities with homelab #{model}..."
    t_start = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    message_ids.each_with_index do |msg_id, idx|
      msg = service.get_user_message("me", msg_id, format: "full")
      headers = {}
      (msg.payload&.headers || []).each { |h| headers[h.name] = h.value }

      date_str = headers["Date"].to_s
      parsed_date = (DateTime.parse(date_str).strftime("%Y-%m-%d") rescue "2026")
      sender = headers["From"].to_s
      subject = headers["Subject"].to_s
      snippet = msg.snippet.to_s.truncate(350)
      label_names = (msg.label_ids || []).map { |id| label_map[id] || id }.reject { |n| n.start_with?("CATEGORY_") }

      prompt = <<~PROMPT
        You are an expert technical recruiting tracker.
        Extract structured job opportunity data from this email.

        EMAIL:
        Date: #{parsed_date}
        From: #{sender}
        Subject: #{subject}
        Labels: #{label_names.join(', ')}
        Snippet: #{snippet}

        RETURN STRICT JSON ONLY:
        {
          "company": "Company Name",
          "role_title": "Role Title (e.g. Staff SWE, Senior Backend)",
          "recruiter_name": "Full Name or Agency",
          "recruiter_email": "email@domain.com",
          "team_or_domain": "e.g. Infrastructure, Fintech, AI",
          "compensation": "Stated comp or 'Unstated'",
          "stage": "Outreach | Follow-up | Interview | Update",
          "action_status": "Review | Waiting on Candidate | Waiting on Recruiter | Closed",
          "summary": "1-sentence summary"
        }
      PROMPT

      parsed = nil
      begin
        parsed = inference.chat_completion(
          model: model,
          messages: [{ role: "user", content: prompt }],
          json_mode: true,
          max_tokens: 300
        )
      rescue StandardError => e
        puts "\n[Inference Error on #{msg_id}]: #{e.message}"
      end

      parsed ||= {}
      rows << [
        parsed_date,
        parsed["company"].presence || subject.truncate(25),
        parsed["role_title"].presence || "Software Engineer",
        parsed["recruiter_name"].presence || sender.split("<").first.strip,
        parsed["recruiter_email"].presence || (sender[/<([^>]+)>/, 1] || sender),
        parsed["team_or_domain"].presence || "General SWE",
        parsed["compensation"].presence || "Unstated",
        parsed["stage"].presence || "Outreach",
        parsed["action_status"].presence || "Review",
        parsed["summary"].presence || snippet.truncate(80),
        label_names.join("; ")
      ]

      print "."
    end
    t_end = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    puts "\nParsed #{rows.size} opportunities in #{(t_end - t_start).round(1)}s (#{(rows.size / (t_end - t_start)).round(2)} emails/sec)!\n"

    # Write CSV
    headers = [
      "Date", "Company", "Role Title", "Recruiter Name", "Recruiter Email",
      "Team / Domain", "Compensation", "Stage", "Action Status", "Summary", "Gmail Labels"
    ]

    csv_path = Rails.root.join("tmp/carnelian-artifacts/swe_recruiters_2026.csv")
    CSV.open(csv_path, "w", write_headers: true, headers: headers) do |csv|
      rows.sort_by { |r| r[0] }.reverse.each { |r| csv << r }
    end

    # Also persist into conversation artifact directory
    artifact_dir = ENV.fetch("CARNELIAN_ARTIFACT_DIR", Rails.root.join("tmp/carnelian-artifacts").to_s)
    FileUtils.mkdir_p(artifact_dir)
    FileUtils.cp(csv_path, File.join(artifact_dir, "swe_recruiters_2026.csv")) rescue nil

    puts ("=" * 70)
    puts "  SPREADSHEET GENERATED SUCCESSFULLY!"
    puts "  CSV File: #{csv_path}"
    puts "  Import directly into Google Sheets: File > Import > Upload"
    puts ("=" * 70) + "\n"
  end

  desc "Extract all-time High-Signal SWE Recruiter outreach & interview emails (Path 1): bin/rails email:export_high_signal_recruiters"
  task :export_high_signal_recruiters, [ :identifier, :model ] => :environment do |_t, args|
    require "csv"

    id_or_email = args[:identifier]
    if id_or_email.blank?
      puts "Usage: bin/rails email:export_high_signal_recruiters[account_id_or_email]"
      next
    end
    model = args[:model] || "gemma4-e4b"

    account = EmailAccount.find_by(id: id_or_email) || EmailAccount.find_by(email: id_or_email)
    if account.nil?
      puts "Account '#{id_or_email}' not found."
      next
    end

    puts "\n" + ("=" * 70)
    puts "  PROJECT CARNELIAN - HIGH-SIGNAL SWE RECRUITER HISTORICAL INGESTION (PATH 1)"
    puts "  Account: #{account.email} | Target Model: #{model}"
    puts ("=" * 70) + "\n"

    service = Google::Apis::GmailV1::GmailService.new
    client = Signet::OAuth2::Client.new(
      token_credential_uri: "https://oauth2.googleapis.com/token",
      client_id: Rails.application.credentials.dig(:google, :client_id),
      client_secret: Rails.application.credentials.dig(:google, :client_secret),
      refresh_token: account.refresh_token
    )
    client.refresh!
    service.authorization = client

    raw_labels = service.list_user_labels("me").labels || []
    label_map = raw_labels.each_with_object({}) { |l, h| h[l.id] = l.name }

    # Path 1 target labels (excluding cold Drips and Job Alerts digests)
    target_names = [
      "SWE/Recruiter (Personalized)",
      "SWE/Interview",
      "SWE Job Opportunities",
      "Recruitment Outreach",
      "SWE/Application Status"
    ]

    target_labels = raw_labels.select { |l| target_names.include?(l.name) }
    puts "High-Signal Target Folders: #{target_labels.map(&:name).join(', ')}"

    message_ids = []
    target_labels.each do |lbl|
      page_token = nil
      loop do
        res = service.list_user_messages("me", label_ids: [lbl.id], max_results: 100, page_token: page_token)
        message_ids.concat((res.messages || []).map(&:id))
        page_token = res.next_page_token
        break if page_token.blank?
      end
    end
    message_ids.uniq!

    puts "Found #{message_ids.size} unique high-signal recruiter emails across all time.\n"

    inference = Carnelian::Inference::Client.new(base_url: "http://localhost:8080/v1", timeout: 60)
    headers = [
      "Date", "Company", "Role Title", "Recruiter Name", "Recruiter Email",
      "Team / Domain", "Compensation", "Stage", "Action Status", "Summary", "Gmail Labels"
    ]

    csv_path = Rails.root.join("tmp/carnelian-artifacts/swe_recruiters_high_signal.csv")
    artifact_dir = ENV.fetch("CARNELIAN_ARTIFACT_DIR", Rails.root.join("tmp/carnelian-artifacts").to_s)
    FileUtils.mkdir_p(artifact_dir)
    rows = []

    t_start = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    message_ids.each_with_index do |msg_id, idx|
      msg = service.get_user_message("me", msg_id, format: "full")
      msg_headers = {}
      (msg.payload&.headers || []).each { |h| msg_headers[h.name] = h.value }

      date_str = msg_headers["Date"].to_s
      parsed_date = (DateTime.parse(date_str).strftime("%Y-%m-%d") rescue "Historical")
      sender = msg_headers["From"].to_s
      subject = msg_headers["Subject"].to_s
      snippet = msg.snippet.to_s.truncate(350)
      label_names = (msg.label_ids || []).map { |id| label_map[id] || id }.reject { |n| n.start_with?("CATEGORY_") }

      prompt = <<~PROMPT
        You are an expert technical recruiting tracker.
        Extract structured job opportunity data from this email.

        EMAIL:
        Date: #{parsed_date}
        From: #{sender}
        Subject: #{subject}
        Labels: #{label_names.join(', ')}
        Snippet: #{snippet}

        RETURN STRICT JSON ONLY:
        {
          "company": "Company Name",
          "role_title": "Role Title (e.g. Staff SWE, Senior Backend)",
          "recruiter_name": "Full Name or Agency",
          "recruiter_email": "email@domain.com",
          "team_or_domain": "e.g. Infrastructure, Fintech, AI",
          "compensation": "Stated comp or 'Unstated'",
          "stage": "Outreach | Follow-up | Interview | Update",
          "action_status": "Review | Waiting on Candidate | Waiting on Recruiter | Closed",
          "summary": "1-sentence summary"
        }
      PROMPT

      parsed = nil
      begin
        parsed = inference.chat_completion(
          model: model,
          messages: [{ role: "user", content: prompt }],
          json_mode: true,
          max_tokens: 280
        )
      rescue StandardError => e
        # Gracefully handle inference exception
      end

      parsed ||= {}
      rows << [
        parsed_date,
        parsed["company"].presence || subject.truncate(25),
        parsed["role_title"].presence || "Software Engineer",
        parsed["recruiter_name"].presence || sender.split("<").first.strip,
        parsed["recruiter_email"].presence || (sender[/<([^>]+)>/, 1] || sender),
        parsed["team_or_domain"].presence || "General SWE",
        parsed["compensation"].presence || "Unstated",
        parsed["stage"].presence || "Outreach",
        parsed["action_status"].presence || "Review",
        parsed["summary"].presence || snippet.truncate(80),
        label_names.join("; ")
      ]

      # Incremental save every 20 emails
      if (idx + 1) % 20 == 0 || (idx + 1) == message_ids.size
        CSV.open(csv_path, "w", write_headers: true, headers: headers) do |csv|
          rows.sort_by { |r| r[0] }.reverse.each { |r| csv << r }
        end
        FileUtils.cp(csv_path, File.join(artifact_dir, "swe_recruiters_high_signal.csv")) rescue nil
        elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - t_start
        rate = (rows.size / elapsed).round(2)
        remaining = ((message_ids.size - rows.size) / [rate, 0.01].max).round(0)
        puts "[Progress #{rows.size}/#{message_ids.size}] #{rate} emails/sec | ~#{remaining}s remaining"
      end
    end

    t_end = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    total_time = (t_end - t_start).round(1)

    puts ("=" * 70)
    puts "  HIGH-SIGNAL INGESTION COMPLETE!"
    puts "  Total Rows: #{rows.size}"
    puts "  Total Time: #{total_time}s (#{(rows.size / total_time).round(2)} emails/sec)"
    puts "  CSV File:   #{csv_path}"
    puts "  Import directly into Google Sheets: File > Import > Upload"

    # Optional auto-publish to Nextcloud if credentials are present
    if ENV["NEXTCLOUD_PASSWORD"].present? || Rails.application.credentials.dig(:nextcloud, :password).present?
      begin
        puts "Publishing to Nextcloud/WebDAV..."
        uploader = Carnelian::Storage::WebdavClient.new
        res = uploader.upload_file(csv_path.to_s, remote_filename: "swe_recruiters_high_signal.csv")
        puts "Published to Nextcloud: #{res[:url]}"
      rescue StandardError => e
        puts "[Nextcloud Publish Error]: #{e.message}"
      end
    end

    puts ("=" * 70) + "\n"
  end

  desc "Index inbound outreach opportunities (noreply skipped): bin/rails email:index_opportunities[all|email]"
  task :index_opportunities, [ :identifier ] => :environment do |_t, args|
    accounts = resolve_lead_export_accounts(args[:identifier])
    next if accounts.nil?

    reports = Carnelian::OpportunityIndexer.new(accounts).run
    summary = Carnelian::OpportunityIndexer.new(accounts).summary(reports)

    puts "\n" + ("=" * 70)
    puts "  OPPORTUNITIES INDEX · inbound outreach only"
    puts ("=" * 70)
    reports.each do |report|
      puts "\nMailbox: #{report.mailbox_email}"
      puts "  scanned=#{report.scanned}  surfaced=#{report.surfaced}  skipped=#{report.skipped}"
      puts "  skip reasons:"
      report.skip_reasons.first(8).each do |reason, count|
        puts "    #{count.to_s.rjust(4)}  #{reason}"
      end
      report.candidates.first(5).each do |candidate|
        puts "  + [#{candidate.kind}/#{candidate.signal}] #{candidate.subject.to_s.truncate(72)}"
      end
      puts "  … #{report.candidates.size - 5} more" if report.candidates.size > 5
    end
    puts "\nTOTAL scanned=#{summary[:scanned]} surfaced=#{summary[:surfaced]} skipped=#{summary[:skipped]}"
    puts ("=" * 70) + "\n"
  end

  desc "Export founder/operator leads (deterministic shortlist + Watchtower verify): bin/rails email:export_founder_leads[all|email,model]"
  task :export_founder_leads, [ :identifier, :model ] => :environment do |_t, args|
    accounts = resolve_lead_export_accounts(args[:identifier])
    next if accounts.nil?

    Carnelian::LeadExport.new(
      kind: :founder,
      accounts: accounts,
      model: args[:model].presence
    ).run!
  end

  desc "Export recruiter/agency demand leads: bin/rails email:export_recruiter_leads[all|email,model]"
  task :export_recruiter_leads, [ :identifier, :model ] => :environment do |_t, args|
    accounts = resolve_lead_export_accounts(args[:identifier])
    next if accounts.nil?

    Carnelian::LeadExport.new(
      kind: :recruiter,
      accounts: accounts,
      model: args[:model].presence
    ).run!
  end

  desc "Backfill tech_stack on accepted lead artifacts: bin/rails email:enrich_lead_tech_stacks[recruiter|founder|all,gemma4-4b]. Set CARNELIAN_YEARLY_MODE=sync to run inline; CARNELIAN_TECH_STACK_FORCE=1 to re-extract."
  task :enrich_lead_tech_stacks, [ :kind, :model ] => :environment do |_t, args|
    $stdout.sync = true
    kind = (args[:kind].presence || "all").downcase
    model = args[:model].presence || "gemma4-4b"
    force = ENV["CARNELIAN_TECH_STACK_FORCE"] == "1"
    use_llm = ENV["CARNELIAN_TECH_STACK_LLM"] != "0"
    mode = ENV.fetch("CARNELIAN_YEARLY_MODE", "job")
    kinds =
      case kind
      when "all" then %w[recruiter founder]
      when "recruiter", "founder" then [ kind ]
      else
        puts "kind must be recruiter, founder, or all"
        next
      end

    if mode == "sync"
      kinds.each do |k|
        Carnelian::LeadTechStackEnricher.new(kind: k, model: model, force: force, use_llm: use_llm).run!
      end
    else
      first, *rest = kinds
      EnrichLeadTechStackJob.perform_later(first, model: model, force: force, use_llm: use_llm, next_kind: rest.first)
      puts "Enqueued EnrichLeadTechStackJob for #{kinds.join(' → ')} (model=#{model}, force=#{force}, llm=#{use_llm})"
    end
  end

  desc "Year-by-year backfill + founder/recruiter exports (enqueues Solid Queue job chain by default): bin/rails email:export_leads_yearly[2023,2026,gemma4-4b]. Set CARNELIAN_YEARLY_MODE=sync to run inline."
  task :export_leads_yearly, [ :start_year, :end_year, :model ] => :environment do |_t, args|
    $stdout.sync = true
    $stderr.sync = true
    start_year = (args[:start_year].presence || 2023).to_i
    end_year = (args[:end_year].presence || Date.current.year).to_i
    model = args[:model].presence || "gemma4-4b"
    limit = (ENV["CARNELIAN_YEARLY_LIMIT"].presence || Carnelian::YearlyLeadPipeline::DEFAULT_LIMIT).to_i
    mode = ENV.fetch("CARNELIAN_YEARLY_MODE", "job")

    if start_year > end_year
      puts "start_year (#{start_year}) must be <= end_year (#{end_year})"
      next
    end

    if mode == "sync"
      puts "Running yearly lead pipeline inline for #{start_year}..#{end_year} (model=#{model})"
      (start_year..end_year).each do |year|
        Carnelian::YearlyLeadPipeline.new(year: year, model: model, limit: limit).run!
      end
      puts "\nYearly lead pipeline complete through #{end_year}."
    else
      YearlyLeadPipelineJob.perform_later(start_year, end_year: end_year, model: model, limit: limit)
      puts "Enqueued YearlyLeadPipelineJob starting #{start_year} through #{end_year} (model=#{model}, limit=#{limit})."
      puts "Each year backfills, exports founder + recruiter lists, writes *_through_YYYY.csv snapshots, then enqueues the next year."
    end
  end

  def resolve_lead_export_accounts(identifier)
    identifier = identifier.presence || "all"
    if identifier == "all"
      EmailAccount.active.order(:id).to_a
    else
      account = EmailAccount.find_by(id: identifier) || EmailAccount.find_by(email: identifier)
      if account.nil?
        puts "Account '#{identifier}' not found."
        return nil
      end
      [ account ]
    end
  end

  desc "Publish an artifact or spreadsheet to Nextcloud: bin/rails email:publish_to_nextcloud[file_path,remote_folder]"
  task :publish_to_nextcloud, [ :file_path, :remote_folder ] => :environment do |_t, args|
    file_path = args[:file_path]
    if file_path.blank?
      puts "Usage: bin/rails email:publish_to_nextcloud[file_path,remote_folder]"
      next
    end
    remote_folder = args[:remote_folder] || "Carnelian-Exports"

    unless File.exist?(file_path)
      puts "Error: File #{file_path} not found."
      next
    end

    puts "Uploading #{file_path} to Nextcloud folder '#{remote_folder}'..."
    uploader = Carnelian::Storage::WebdavClient.new
    res = uploader.upload_file(file_path, remote_folder: remote_folder)
    puts "Success! File published to: #{res[:url]}"
  end

  def triage_candidates!(account, messages)
    triage_count = 0
    candidates = (Array(messages) + Carnelian::TriageService.stale_for(account).to_a).uniq
    candidates.each do |msg|
      stale = msg.triage_record&.classification_version != Carnelian::TriageService::CLASSIFICATION_VERSION
      next unless !msg.triaged? || stale

      Carnelian::TriageService.new(msg).triage!
      triage_count += 1
    end
    triage_count
  end
end
