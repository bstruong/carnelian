# frozen_string_literal: true

class ProcessingQueueController < ApplicationController
  def index
    @accounts = EmailAccount.active.order(:id)
    @current_account = @accounts.find_by(id: params[:account_id]) if params[:account_id].present?
    scope = @current_account ? @current_account.triage_records : TriageRecord.where(email_account: @accounts)
    @personal_inbox = @current_account&.personal_inbox?
    session = Carnelian::InboxSession.new(accounts: @accounts, current_account: @current_account)

    @records = session.process_records
    @remaining_count = session.process_count
    @resolved_today = scope.where(resolved_at: Time.current.beginning_of_day..).count
  end
end
