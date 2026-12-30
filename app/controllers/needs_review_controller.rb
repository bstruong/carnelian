# frozen_string_literal: true

class NeedsReviewController < ApplicationController
  def index
    @accounts = EmailAccount.active.order(:id)
    @current_account = @accounts.find_by(id: params[:account_id]) if params[:account_id].present?
    scope = @current_account ? @current_account.triage_records : TriageRecord.where(email_account: @accounts)
    @records = scope.needs_review.includes(:email_message, :email_account)
  end
end
