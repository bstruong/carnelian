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
    chosen = params[:label].to_s
    predicted = sample.predicted_labels_data
    if chosen.present?
      return refuse_unknown_label unless existing_label?(sample, chosen)
      return save_override!(sample, chosen) unless same_labels?(predicted, [ chosen ])
    end

    save_answer!(sample, predicted, "review_confirm")
    redirect_to accuracy_path(filter_params), notice: "Saved #{label_text(predicted)} as correct."
  end

  def destroy
    Correction.find(params[:id]).destroy!
    redirect_to accuracy_path(filter_params), notice: "Answer removed. That email is back in the review list."
  end

  def pick_label
    sample = review_sample
    chosen = params[:label].to_s
    return refuse_unknown_label unless existing_label?(sample, chosen)

    save_override!(sample, chosen)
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

  def save_override!(sample, chosen)
    save_answer!(sample, [ chosen ], "review_override")
    predicted = sample.predicted_labels_data
    redirect_to accuracy_path(filter_params), notice: "Saved #{chosen} instead of #{label_text(predicted)}."
  end

  def existing_label?(sample, name)
    sample.email_account.gmail_labels.exists?(name: name)
  end

  def refuse_unknown_label
    redirect_to accuracy_path(filter_params), alert: "Pick an existing label on this account."
  end

  def same_labels?(left, right)
    left.map(&:to_s).uniq.sort == right.map(&:to_s).uniq.sort
  end

  def label_text(labels)
    labels.join(", ").presence || "(none)"
  end

  def filter_params
    params[:account_id].present? ? { account_id: params[:account_id] } : {}
  end
end
