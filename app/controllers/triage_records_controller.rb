# frozen_string_literal: true

class TriageRecordsController < ApplicationController
  before_action :set_record

  def show
  end

  def approve
    @record.approve!(train: ActiveModel::Type::Boolean.new.cast(params[:train]))

    respond_to do |format|
      format.turbo_stream
      format.html { redirect_to root_path(account_id: @record.email_account_id), notice: "Approved and labeled email." }
    end
  end

  def reject
    @record.reject!(feedback: params[:feedback])

    respond_to do |format|
      format.turbo_stream
      format.html { redirect_to root_path(account_id: @record.email_account_id), notice: "Dismissed triage proposal." }
    end
  end

  def correct
    labels = params[:labels].is_a?(Array) ? params[:labels] : params[:labels].to_s.split(",").map(&:strip)
    @record.correct!(
      new_labels: labels,
      feedback: params[:feedback],
      train: ActiveModel::Type::Boolean.new.cast(params[:train])
    )

    respond_to do |format|
      format.turbo_stream
      format.html { redirect_to root_path(account_id: @record.email_account_id), notice: "Applied corrected labels." }
    end
  end

  def route
    destination = params[:destination].to_s
    @record.route_to!(
      destination,
      train: params[:train].nil? ? true : ActiveModel::Type::Boolean.new.cast(params[:train]),
      feedback: params[:feedback],
      category: params[:category],
      action_required: params[:action_required].nil? ? nil : ActiveModel::Type::Boolean.new.cast(params[:action_required])
    )

    respond_to do |format|
      format.turbo_stream { render :approve }
      format.html { redirect_back fallback_location: processing_queue_path, notice: "Routed to #{destination.humanize}." }
    end
  end

  def done
    @record.done!
    notice = @record.email_account.personal_inbox? ? "Archived. Removed from Gmail INBOX." : "Done. Removed from Focus."
    redirect_back fallback_location: root_path, notice: notice
  end

  def snooze
    duration = params[:duration].presence_in(%w[tomorrow next_week]) || "tomorrow"
    time = duration == "next_week" ? 1.week.from_now.beginning_of_day + 9.hours : 1.day.from_now.beginning_of_day + 9.hours
    @record.snooze_until!(time)
    redirect_back fallback_location: root_path, notice: "Snoozed until #{time.to_fs(:short)}."
  end

  def reopen
    @record.reopen!
    redirect_back fallback_location: root_path, notice: "Returned to your open list."
  end

  def dismiss
    @record.dismiss!
    redirect_back fallback_location: processing_queue_path, notice: "Dismissed."
  end

  private

  def set_record
    @record = TriageRecord.find(params[:id])
    # Lets Turbo Stream responses refresh the right counter (unified vs. per-account view).
    @view_all = params[:view] == "all"
  end
end
