class HaverDashboardController < ApplicationController
  skip_before_action :authenticate_user!, if: -> { !ptm? }

  helper EnvasadoraDashboardHelper

  def index
    if ptm?
      @date_range = date_range_filter
      @dashboard = PtmDashboard.new(params[:period], date_range: @date_range.range, rate_mode: params[:rate]) unless @date_range.error
      return render :ptm, status: @date_range.error ? :unprocessable_entity : :ok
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
    @report = HaverDashboard.new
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
