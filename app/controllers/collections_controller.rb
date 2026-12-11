# frozen_string_literal: true

class CollectionsController < ApplicationController
  COLLECTIONS = {
    "briefing" => { title: "Briefing", scope: :briefings, description: "Newsletters and updates worth scanning." },
    "receipts" => { title: "Receipts", scope: :receipts, description: "Purchases and payment confirmations, kept out of Focus." },
    "shipping" => { title: "Shipping", scope: :shipping, description: "Packages, deliveries, and exceptions." },
    "applications" => { title: "Applications", scope: :applications, description: "ATS confirmations and job application status updates." }
  }.freeze

  def show
    @collection = COLLECTIONS.fetch(params[:id])
    @accounts = EmailAccount.active.order(:id)
    @current_account = @accounts.find_by(id: params[:account_id]) if params[:account_id].present?
    scope = @current_account ? @current_account.triage_records : TriageRecord.where(email_account: @accounts)
    relation = scope.public_send(@collection[:scope])

    @records = relation.joins(:email_message).includes(:email_message, :email_account)
      .order("email_messages.received_at DESC", "email_messages.id DESC").limit(100)
    @unread_count = @records.count { |record| record.email_message.remote_labels_data.include?("UNREAD") }
  end
end
