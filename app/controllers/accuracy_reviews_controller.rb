# frozen_string_literal: true

class AccuracyReviewsController < ApplicationController
  def index
    @accounts = EmailAccount.active.order(:id)
    @current_account = @accounts.find_by(id: params[:account_id]) if params[:account_id].present?
    scope = AccuracySample.pending_review.includes(:email_message, email_account: :gmail_labels)
    scope = scope.where(email_account_id: @current_account.id) if @current_account
    @samples = scope.order(:id)
    reviewed = Correction.includes(:email_message, :email_account).order(created_at: :desc, id: :desc)
    reviewed = reviewed.where(email_account_id: @current_account.id) if @current_account
    @corrections = reviewed.limit(20)
    shown = @current_account ? [ @current_account ] : @accounts
    @progress = Carnelian::Eval::AccuracyProgress.for_accounts(shown)
  end

  def confirm
    sample = review_sample
    save_answer!(sample, sample.predicted_labels_data, "review_confirm")
    redirect_to accuracy_path(filter_params)
  end

  def destroy
    Correction.find(params[:id]).destroy!
    redirect_to accuracy_path(filter_params)
  end

  def pick_label
    sample = review_sample
    chosen = params[:label].to_s
    unless sample.email_account.gmail_labels.exists?(name: chosen)
      redirect_to accuracy_path(filter_params)
      return
    end

    save_answer!(sample, [ chosen ], "review_override")
    redirect_to accuracy_path(filter_params)
  end

  private

  def review_sample
    AccuracySample.pending_review.find(params[:id])
  end

  def save_answer!(sample, labels, source)
    Correction.create!(
      email_account: sample.email_account, email_message: sample.email_message,
      from_labels_data: sample.predicted_labels_data, to_labels_data: labels, source: source
    )
  end

  def filter_params
    params[:account_id].present? ? { account_id: params[:account_id] } : {}
  end
end
