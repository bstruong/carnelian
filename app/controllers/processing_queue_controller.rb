# frozen_string_literal: true

class ProcessingQueueController < ApplicationController
  def index
    @accounts = EmailAccount.active.order(:id)
    @current_account = @accounts.find_by(id: params[:account_id]) if params[:account_id].present?
    scope = @current_account ? @current_account.triage_records : TriageRecord.where(email_account: @accounts)
    @personal_inbox = @current_account&.personal_inbox?
    queue = @personal_inbox ? scope.gmail_inbox : scope.processing_queue

    @records = queue.includes(:email_message, :email_account).limit(50)
    @remaining_count = queue.unscope(:order).count
    @resolved_today = scope.where(resolved_at: Time.current.beginning_of_day..).count
  end
end
