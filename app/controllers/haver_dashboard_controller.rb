class HaverDashboardController < ApplicationController
  skip_before_action :authenticate_user!, only: :index

  helper EnvasadoraDashboardHelper

  def index
    filters = params.permit(:period, :ideal).to_h
    if params[:cutoff].present? && filters[:period].blank?
      @cutoff = parse_cutoff(params[:cutoff])
      filters.merge!(HaverDailyReport.dashboard_filters(@cutoff))
    end
    @report = HaverDashboard.new(filters)
    @day_filters = params.permit(:period, :ideal).to_h
    @day_filters[:cutoff] = @cutoff.iso8601(6) if @cutoff
    @day = HaverDay.new(@report.dashboard.consultation_date(params[:day]), cutoff: @cutoff)
  rescue HaverDashboard::InvalidFilter, EnvasadoraDashboard::InvalidFilter => error
    flash.now[:alert] = error.message
    @cutoff = nil
    @report = HaverDashboard.new
    render :index, status: :unprocessable_entity
  end

  private

  def parse_cutoff(value)
    HaverDailyReport::CHILE.rfc3339(value.to_s)
  rescue ArgumentError
    raise HaverDashboard::InvalidFilter, "El corte del informe no es válido."
  end
end
