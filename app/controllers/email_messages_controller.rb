# frozen_string_literal: true

class EmailMessagesController < ApplicationController
  def show
    @message = EmailMessage.includes(:email_account, :triage_record).find(params[:id])
    Carnelian::EmailHtmlHydrator.call(@message)
    @record = @message.triage_record
    @show_images = params[:show_images] == "1"
  end
end
