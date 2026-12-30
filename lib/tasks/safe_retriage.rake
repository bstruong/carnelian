# frozen_string_literal: true

namespace :email do
  desc "Dry-run safe retriage: bin/rails \"email:safe_retriage_dry_run[account,limit,start_on,end_on]\""
  task :safe_retriage_dry_run, [ :identifier, :limit, :start_on, :end_on ] => :environment do |_t, args|
    run_safe_retriage!(args, apply: false)
  end

  desc "Apply safe retriage. Requires CONFIRM=retriage"
  task :safe_retriage_apply, [ :identifier, :limit, :start_on, :end_on ] => :environment do |_t, args|
    abort "Refusing APPLY without CONFIRM=retriage" unless ENV["CONFIRM"].to_s == "retriage"

    run_safe_retriage!(args, apply: true)
  end

  def run_safe_retriage!(args, apply:)
    account = EmailAccount.find_by(id: args[:identifier]) || EmailAccount.find_by(email: args[:identifier])
    abort "No email account found." unless account

    start_on = parse_retriage_date(args[:start_on])
    end_on = parse_retriage_date(args[:end_on])
    abort "End date must be on or after the start date." if start_on && end_on && end_on < start_on

    service = Carnelian::SafeRetriageService.new(
      account, limit: (args[:limit].presence || Carnelian::SafeRetriageService::DEFAULT_LIMIT),
      start_on: start_on, end_on: end_on, inbox_only: ENV["INBOX_ONLY"].to_s != "0"
    )
    summary = apply ? service.apply! : service.dry_run!
    mode = apply ? "APPLY" : "dry-run"
    puts "Safe retriage #{mode} account ##{account.id}"
    %i[scanned predicted skipped errors applied review].each { |key| puts "  #{key}: #{summary[key]}" }
  end

  def parse_retriage_date(value)
    return if value.blank?

    Date.parse(value.to_s)
  rescue ArgumentError, TypeError
    abort "Invalid date #{value.inspect}"
  end
end
