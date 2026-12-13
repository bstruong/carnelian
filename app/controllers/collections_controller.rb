# frozen_string_literal: true

class CollectionsController < ApplicationController
  COLLECTIONS = {
    "interviews" => { title: "Interviews", scope: :interviews, description: "Interview scheduling and follow-ups." },
    "recruiters" => { title: "Recruiters", scope: :recruiters, description: "Recruiter and agency outreach." },
    "applications" => { title: "Applications", scope: :applications, description: "ATS confirmations and application status." },
    "digests" => { title: "Digests", scope: :digests, description: "Newsletters and job alerts." },
    "events" => { title: "Events", scope: :events, description: "Meetups, RSVPs, and calendar mail." },
    "security" => { title: "Security", scope: :security_mail, description: "Account security and phishing threats." },
    "uncategorized" => { title: "Uncategorized", scope: :uncategorized, description: "Labeled none of the six flats; off Home." },
    # Legacy glance aliases until dashboard glance remaps (PR5c).
    "briefing" => { title: "Digests", scope: :digests, description: "Newsletters and job alerts." },
    "receipts" => { title: "Receipts", scope: :receipts, description: "Purchases and payment confirmations." },
    "shipping" => { title: "Shipping", scope: :shipping, description: "Packages, deliveries, and exceptions." }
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
