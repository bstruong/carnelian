# frozen_string_literal: true

class NeedsReviewController < ApplicationController
  def index
    @accounts = EmailAccount.active.order(:id)
    @current_account = @accounts.find_by(id: params[:account_id]) if params[:account_id].present?
    scope = @current_account ? @current_account.triage_records : TriageRecord.where(email_account: @accounts)
    @records = scope.needs_review.includes(:email_message, email_account: :gmail_labels)
  end

  def confirm
    record = review_record
    result = Carnelian::ExistingLabelApply.new(record.email_account).apply!(
      record.email_message, labels: record.classifier_labels_data, previously_applied: record.applied_labels_data
    )
    record.update!(
      applied_labels_data: result[:add_labels],
      confidence_band: TriageRecord::BAND_HIGH,
      status: TriageRecord::STATUS_APPROVED,
      reviewed_at: Time.current
    )
    redirect_to needs_review_path
  end

  def leave_unlabeled
    review_record.update!(confidence_band: nil, reviewed_at: Time.current)
    redirect_to needs_review_path
  end

  def pick_label
    record = review_record
    chosen = params[:label].to_s
    unless record.email_account.gmail_labels.exists?(name: chosen)
      redirect_to needs_review_path
      return
    end

    result = Carnelian::ExistingLabelApply.new(record.email_account).apply!(
      record.email_message, labels: [ chosen ], previously_applied: record.applied_labels_data
    )
    record.update!(
      applied_labels_data: result[:add_labels],
      classifier_labels_data: [ chosen ],
      confidence_band: TriageRecord::BAND_HIGH,
      status: TriageRecord::STATUS_APPROVED,
      reviewed_at: Time.current
    )
    redirect_to needs_review_path
  end

  private

  def review_record
    TriageRecord.needs_review.find(params[:id])
  end
end
