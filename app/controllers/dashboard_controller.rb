# frozen_string_literal: true

class DashboardController < ApplicationController
  def index
    @accounts = EmailAccount.active.order(:id)
    @current_account = @accounts.find_by(id: params[:account_id]) if params[:account_id].present?
    @scope = @current_account ? @current_account.triage_records : TriageRecord.where(email_account: @accounts)

    TriageRecord.snoozed_due.update_all(queue_state: TriageRecord::QUEUE_OPEN, snoozed_until: nil)
    @personal_inbox = @current_account&.personal_inbox?
    work = @personal_inbox ? @scope.gmail_inbox : @scope.actionable
    @actionable = work.includes(:email_message, :email_account).limit(12)
    @up_next = @scope.where(queue_state: TriageRecord::QUEUE_SNOOZED)
      .where(snoozed_until: Time.current..Time.current.end_of_day)
      .includes(:email_message, :email_account).order(:snoozed_until).limit(5)
    @process_count = @personal_inbox ? @scope.gmail_inbox.unscope(:order).count : @scope.processing_queue.count
    glance = @personal_inbox ? @scope.gmail_inbox : @scope
    if @personal_inbox
      @digests_count = glance.digests.count
      @applications_count = glance.applications.count
      @security_count = glance.security_mail.count
      @uncategorized_count = glance.uncategorized.count
    else
      today = Time.current.beginning_of_day..
      @digests_count = glance.digests.where(created_at: today).count
      @applications_count = glance.applications.where(created_at: today).count
      @security_count = glance.security_mail.where(created_at: today).count
      @uncategorized_count = glance.uncategorized.where(created_at: today).count
    end
  end
end
