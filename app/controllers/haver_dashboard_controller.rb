class HaverDashboardController < ApplicationController
  skip_before_action :authenticate_user!, if: -> { !ptm? }

  helper EnvasadoraDashboardHelper

  def index
    @ptm = ptm?
    @period = params[:period].presence_in(HaverPeriod::OPTIONS.keys) if params[:from].blank? && params[:to].blank?
    @period ||= "30" if params[:from].blank? && params[:to].blank? && params[:cutoff].blank?
    if @ptm
      range = date_range_filter(max_days: 3661)
      raise HaverDashboard::InvalidFilter, range.error if range.error

      dates = range.range || HaverPeriod.range(@period, PtmReport)
      @report = PtmHaverDashboard.new(dates, params[:ideal])
      return
    end

    filters = params.permit(:from, :to, :period, :ideal).to_h
    if params[:cutoff].present? && filters[:period].blank?
      @cutoff = parse_cutoff(params[:cutoff])
      filters.merge!(HaverDailyReport.dashboard_filters(@cutoff)) if filters[:from].blank? && filters[:to].blank?
      filters[:reported_before] = @cutoff
    end
    if @period && filters[:from].blank? && filters[:to].blank?
      dates = HaverPeriod.range(@period, EnvasadoraReport)
      filters.merge!(from: dates.begin.iso8601, to: dates.end.iso8601)
    end
    @report = HaverDashboard.new(filters)
  rescue HaverDashboard::InvalidFilter, EnvasadoraDashboard::InvalidFilter => error
    flash.now[:alert] = error.message
    @period = nil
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
