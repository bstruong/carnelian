# frozen_string_literal: true

class OpportunitiesController < ApplicationController
  before_action :load_year
  before_action :load_catalog
  before_action :load_opportunity, only: %i[show confirm export dismiss]

  def index
    @opportunities = @catalog.all
    @stats = @catalog.stats
  end

  def show
    @thread_messages = @catalog.thread_messages(@opportunity)
    @analyze_chat = AnalyzeChat.find_for_opportunity(@opportunity)
    @analyze_messages = @analyze_chat&.analyze_messages.to_a || []
  end


  def confirm
    @payload = @catalog.export_payload(@opportunity)
  end

  # Preview-only stub: Circles ingest lives in a separate lane.
  def export
    redirect_to opportunities_path(year: year_param), notice: "Marked ready for Circles · #{@opportunity.company} · #{@opportunity.role} (export not wired yet)"
  end

  def dismiss
    redirect_to opportunities_path(year: year_param), notice: "Dismissed as not outreach · #{@opportunity.company}"
  end

  private

  def load_year
    @year = parse_year(params[:year])
  end

  def load_catalog
    # Index list respects year filter (default 2026). Member actions load all
    # years so deep links still resolve after a year change.
    catalog_year = action_name == "index" ? @year : nil
    @catalog = Carnelian::OpportunityCatalog.default(year: catalog_year)
  end

  def load_opportunity
    @opportunity = @catalog.find(params[:id])
    return if @opportunity

    redirect_to opportunities_path(year: year_param), alert: "That opportunity is hidden or missing from the default outreach queue."
  end

  def parse_year(raw)
    return nil if raw.to_s == "all"
    return Carnelian::OpportunityCatalog::DEFAULT_YEAR if raw.blank?

    value = raw.to_i
    value.positive? ? value : Carnelian::OpportunityCatalog::DEFAULT_YEAR
  end

  def year_param
    @year.nil? ? "all" : @year
  end
  helper_method :year_param
end
