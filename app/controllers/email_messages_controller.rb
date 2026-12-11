# frozen_string_literal: true

class EmailMessagesController < ApplicationController
  def show
    @message = EmailMessage.includes(:email_account, :triage_record).find(params[:id])
    @record = @message.triage_record
  end
end
