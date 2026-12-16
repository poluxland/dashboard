class SiloDefaultsController < ApplicationController
  before_action :require_silo_access

  def show
    @defaults = SiloDefault.for_user(current_user[:email])
    respond_to do |format|
      format.html
      format.json { render json: @defaults }
    end
  end

  def update
    @defaults = params.fetch(:silos, {}).permit(*EnvasadoraReport::SILO_CEMENT_FIELDS).to_h
    if SiloDefault.save_shared(@defaults)
      redirect_to envasadora_reports_path, notice: "Se guardaron los cementos para los próximos reportes de las tres cuentas."
    else
      flash.now[:alert] = "Selecciona un tipo de cemento válido para cada silo."
      render :show, status: :unprocessable_entity
    end
  end

  private

  def require_silo_access
    return if SiloDefault.available_to?(current_user[:email])

    redirect_to envasadora_reports_path, alert: "No tienes permisos para configurar los silos."
  end
end
