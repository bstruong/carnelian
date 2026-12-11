# frozen_string_literal: true

module Opportunities
  class AnalyzeChatsController < ApplicationController
    before_action :load_opportunity

    def create
      chat = AnalyzeChat.for_opportunity!(@opportunity)
      history = chat.history_for_inference
      # Drop any leftover session-backed history so cookies stay auth-sized.
      clear_legacy_session_history!

      result = Carnelian::OpportunityAnalyzeChat.new(
        opportunity: @opportunity,
        email_message: @email_message,
        thread_messages: @thread_messages,
        history: history
      ).call(params[:message].to_s)

      @user_message = result.user_message
      @assistant_message = result.assistant_message
      @error = result.error
      @offline = result.offline

      if result.error.blank? && result.assistant_message.present?
        chat.append_turn!(user_content: result.user_message, assistant_content: result.assistant_message)
      end

      respond_to do |format|
        format.turbo_stream
        format.html { redirect_to opportunity_path(@opportunity.id), notice: notice_for(result) }
      end
    end

    private

    def load_opportunity
      catalog = Carnelian::OpportunityCatalog.default(year: nil)
      @opportunity = catalog.find(params[:opportunity_id])
      unless @opportunity
        redirect_to opportunities_path, alert: "That opportunity is hidden or missing from the default outreach queue."
        return
      end

      @email_message = EmailMessage.includes(:email_account, :triage_record).find_by(id: @opportunity.email_message_id)
      @thread_messages = catalog.thread_messages(@opportunity)
    end

    def clear_legacy_session_history!
      session.delete("analyze_chat:#{@opportunity.id}")
      thread_key = @opportunity.provider_thread_id.to_s.presence
      session.delete("analyze_chat:#{thread_key}") if thread_key.present?
    end

    def notice_for(result)
      return result.error if result.error.present?

      "Analyze replied."
    end
  end
end
