class HaverDashboardController < ApplicationController
  skip_before_action :authenticate_user!, if: -> { !ptm? }

  helper EnvasadoraDashboardHelper

  def index
    @ptm = ptm?
    if @ptm
      range = date_range_filter(max_days: 3661)
      raise HaverDashboard::InvalidFilter, range.error if range.error

      @report = PtmHaverDashboard.new(range.range, params[:ideal])
      return
    end

    filters = params.permit(:from, :to, :period, :ideal).to_h
    if params[:cutoff].present? && filters[:period].blank?
      @cutoff = parse_cutoff(params[:cutoff])
      filters.merge!(HaverDailyReport.dashboard_filters(@cutoff)) if filters[:from].blank? && filters[:to].blank?
      filters[:reported_before] = @cutoff
    end
    @report = HaverDashboard.new(filters)
  rescue HaverDashboard::InvalidFilter, EnvasadoraDashboard::InvalidFilter => error
    flash.now[:alert] = error.message
    @cutoff = nil
    @report = @ptm ? PtmHaverDashboard.new : HaverDashboard.new
    render :index, status: :unprocessable_entity
  end

  private

  def ptm?
    params[:plant] == "ptm"
  end

  def parse_cutoff(value)
    HaverDailyReport::CHILE.rfc3339(value.to_s)
  rescue ArgumentError
    raise HaverDashboard::InvalidFilter, "El corte del informe no es válido."
  end
end
