# frozen_string_literal: true

class SenderRulesController < ApplicationController
  before_action :set_rule, only: [ :destroy, :update ]

  def index
    @accounts = EmailAccount.active.includes(:sender_rules)
    @rules = SenderRule.recent.includes(:email_account).limit(200)
  end

  def create
    account = EmailAccount.find(params[:email_account_id])
    pattern = (params[:pattern].presence || params[:sender]).to_s.strip.downcase

    if pattern.start_with?("@") || params[:match_type] == "domain"
      domain = pattern.delete_prefix("@").split("@").last
      @rule = account.sender_rules.find_or_initialize_by(pattern: "@#{domain}")
      @rule.match_type = "domain"
      @rule.destination = params[:destination]
      @rule.source = "manual"
      @rule.save!
    else
      @rule = SenderRule.upsert_for!(
        account,
        sender: pattern,
        destination: params[:destination],
        source: "manual"
      )
    end

    redirect_to sender_rules_path, notice: "Training rule saved for #{@rule.pattern}."
  rescue ActiveRecord::RecordInvalid, ArgumentError => e
    redirect_to sender_rules_path, alert: e.message
  end

  def update
    @rule.update!(destination: params[:destination]) if params[:destination].present?
    redirect_to sender_rules_path, notice: "Updated rule for #{@rule.pattern}."
  end

  def destroy
    pattern = @rule.pattern
    @rule.destroy!
    redirect_to sender_rules_path, notice: "Removed training for #{pattern}."
  end

  private

  def set_rule
    @rule = SenderRule.find(params[:id])
  end
end
