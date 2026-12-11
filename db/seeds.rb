# frozen_string_literal: true

# Bootstrap a real mailbox shell only. Never invent synthetic EmailMessage rows —
# those come exclusively from Gmail sync against accounts with credentials.

primary_email = ENV["PRIMARY_EMAIL"].to_s.strip

if primary_email.blank?
  puts "Skipping account seed (set PRIMARY_EMAIL to a real mailbox to bootstrap an account shell)."
  return
end

if primary_email.match?(/@(?:example\.com|example\.local|localhost)\z/i)
  puts "Refusing to seed synthetic #{primary_email.inspect} — use a real mailbox address."
  return
end

account = EmailAccount.find_or_create_by!(email: primary_email) do |acc|
  acc.name = ENV.fetch("PRIMARY_ACCOUNT_NAME", "Primary Gmail")
  acc.provider = ENV["CARNELIAN_GMAIL_PROVIDER"] || ENV.fetch("BETA_GMAIL_PROVIDER", "gmail")
  acc.active = true
  acc.settings_data = {
    "auto_label_threshold" => 0.85,
    "auto_archive_p4" => true,
    "auto_quarantine_phishing" => false,
    "notify_on_p1" => true,
    "notify_on_uncertain" => true,
    "digest_enabled" => true,
    "digest_hour" => 7,
    "llm_enrichment_enabled" => true,
    "model_preset" => "gemma4-4b",
    "deep_audit_model_preset" => "gemma4-27b",
    "ntfy_url" => ENV.fetch("NTFY_URL", "")
  }
  acc.taxonomy_data = EmailAccount::DEFAULT_TAXONOMY
end

if account.provider == "mock"
  puts "Account #{account.email} is provider=mock; leaving messages empty until a real Gmail connect."
else
  puts "✓ Initialized primary account shell: #{account.name} (#{account.email})"
  puts "  Run `bin/rails email:connect_account` / sync to load real mail — seeds never invent messages."
end
