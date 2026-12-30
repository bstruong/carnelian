# frozen_string_literal: true

class EmailAccountsController < ApplicationController
  before_action :set_account, only: [ :show, :sync, :update, :retriage_dry_run, :retriage_apply ]

  def index
    @accounts = EmailAccount.order(:id)
    @message_counts = EmailMessage.group(:email_account_id).count
    @recent_backfills = GmailBackfill.includes(:email_account).recent.limit(8)
  end

  def show
  end

  def sync
    @account.mark_sync_queued!
    SyncAndTriageAccountJob.perform_later(@account.id)

    respond_with_sync_queued("Sync queued for #{@account.name}. GPU runs only for new or reclassified mail.")
  end

  def sync_all
    accounts = EmailAccount.active.to_a
    accounts.each(&:mark_sync_queued!)
    BatchSyncAndTriageJob.perform_later

    respond_with_sync_queued(
      "Sync queued for #{accounts.size} #{"account".pluralize(accounts.size)}. GPU runs only for new or reclassified mail."
    )
  end

  def backfill
    start_on = parse_date(params[:start_on])
    end_on = parse_date(params[:end_on])
    if start_on.blank?
      redirect_to email_accounts_path, alert: "Start date is required for a range backfill."
      return
    end
    if end_on.present? && end_on < start_on
      redirect_to email_accounts_path, alert: "End date must be on or after the start date."
      return
    end

    accounts = resolve_backfill_accounts(params[:email_account_id])
    if accounts.empty?
      redirect_to email_accounts_path, alert: "No active Gmail accounts available for backfill."
      return
    end

    begin
      created = Carnelian::GmailBackfillService.enqueue!(
        accounts: accounts,
        start_on: start_on,
        end_on: end_on
      )
    rescue ArgumentError => e
      redirect_to email_accounts_path, alert: e.message.to_s.humanize + "."
      return
    end

    range = end_on.present? ? "#{start_on} → #{end_on}" : "since #{start_on}"
    respond_with_sync_queued(
      "Backfill queued for #{created.size} #{"account".pluralize(created.size)} (#{range}). " \
      "Older mail pages into Opportunities after triage; incremental sync is unchanged."
    )
  end

  def retriage_dry_run
    run_retriage!(apply: false)
  end

  def retriage_apply
    unless params[:confirm].to_s == "retriage"
      redirect_to email_account_path(@account), alert: "Apply retriage requires confirm=retriage."
      return
    end

    run_retriage!(apply: true)
  end

  def update
    if params[:taxonomy_yaml].present?
      parsed = YAML.safe_load(params[:taxonomy_yaml])
      @account.taxonomy_data = parsed
    end

    if params[:settings].present?
      merged = @account.settings_data.merge(settings_params)
      merged.delete("auto_archive_p4") # label-only: setting retired
      @account.settings_data = merged
    end

    if @account.save
      redirect_to email_account_path(@account), notice: "Account taxonomy and settings updated."
    else
      render :show, status: :unprocessable_entity
    end
  end

  private

  def respond_with_sync_queued(notice)
    respond_to do |format|
      format.turbo_stream do
        render turbo_stream: turbo_stream.prepend("flash", partial: "layouts/flash", locals: { notice: notice, alert: nil })
      end
      format.html { redirect_to email_accounts_path, notice: notice }
    end
  end

  def set_account
    @account = EmailAccount.find(params[:id])
  end

  def run_retriage!(apply:)
    summary = Carnelian::SafeRetriageService.new(@account, limit: 25).public_send(apply ? :apply! : :dry_run!)
    mode = apply ? "Apply" : "Dry-run"
    redirect_to email_account_path(@account), notice:
      "#{mode} retriage scanned=#{summary.scanned} predicted=#{summary.predicted} " \
      "skipped=#{summary.skipped} errors=#{summary.errors} applied=#{summary.applied} review=#{summary.review}."
  rescue StandardError => e
    redirect_to email_account_path(@account), alert: "Retriage stopped: #{e.message}"
  end

  def settings_params
    raw = params.require(:settings).permit(
      :auto_quarantine_phishing,
      :notify_on_p1,
      :notify_on_uncertain,
      :digest_enabled,
      :digest_hour,
      :llm_enrichment_enabled,
      :linkedin_dms_only,
      :file_job_applications,
      :model_preset,
      :deep_audit_model_preset
    ).to_h

    {
      "auto_quarantine_phishing" => cast_bool(raw["auto_quarantine_phishing"]),
      "notify_on_p1" => cast_bool(raw["notify_on_p1"]),
      "notify_on_uncertain" => cast_bool(raw["notify_on_uncertain"]),
      "digest_enabled" => cast_bool(raw["digest_enabled"]),
      "digest_hour" => (raw["digest_hour"].presence || @account.settings_data["digest_hour"]).to_i,
      "llm_enrichment_enabled" => cast_bool(raw.key?("llm_enrichment_enabled") ? raw["llm_enrichment_enabled"] : @account.settings_data["llm_enrichment_enabled"]),
      "linkedin_dms_only" => cast_bool(raw.key?("linkedin_dms_only") ? raw["linkedin_dms_only"] : @account.settings_data["linkedin_dms_only"]),
      "file_job_applications" => cast_bool(raw.key?("file_job_applications") ? raw["file_job_applications"] : @account.settings_data["file_job_applications"]),
      "model_preset" => raw["model_preset"].presence || @account.settings_data["model_preset"],
      "deep_audit_model_preset" => raw["deep_audit_model_preset"].presence || @account.settings_data["deep_audit_model_preset"]
    }
  end

  def cast_bool(value)
    ActiveModel::Type::Boolean.new.cast(value)
  end

  def parse_date(value)
    return if value.blank?

    Date.parse(value.to_s)
  rescue ArgumentError, TypeError
    nil
  end

  def resolve_backfill_accounts(account_id)
    if account_id.blank? || account_id == "all"
      EmailAccount.active.order(:id).to_a
    else
      account = EmailAccount.active.find_by(id: account_id)
      account ? [ account ] : []
    end
  end
end
