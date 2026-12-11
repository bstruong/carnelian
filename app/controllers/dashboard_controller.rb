# frozen_string_literal: true

class DashboardController < ApplicationController
  def index
    @accounts = EmailAccount.active.order(:id)
    @current_account = @accounts.find_by(id: params[:account_id]) if params[:account_id].present?
    @scope = @current_account ? @current_account.triage_records : TriageRecord.where(email_account: @accounts)

    TriageRecord.snoozed_due.update_all(queue_state: TriageRecord::QUEUE_OPEN, snoozed_until: nil)
    @actionable = @scope.actionable.includes(:email_message, :email_account).limit(12)
    @up_next = @scope.where(queue_state: TriageRecord::QUEUE_SNOOZED)
      .where(snoozed_until: Time.current..Time.current.end_of_day)
      .includes(:email_message, :email_account).order(:snoozed_until).limit(5)
    @process_count = @scope.processing_queue.count
    @briefing_count = @scope.briefings.where(created_at: Time.current.beginning_of_day..).count
    @receipts_count = @scope.receipts.where(created_at: Time.current.beginning_of_day..).count
    @shipping_count = @scope.shipping.where(created_at: Time.current.beginning_of_day..).count
    @applications_count = @scope.applications.where(created_at: Time.current.beginning_of_day..).count
  end
end
