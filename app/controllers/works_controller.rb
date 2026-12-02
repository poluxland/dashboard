class WorksController < ApplicationController
  before_action :set_work, only: %i[ show edit update destroy email send_email ]

  # GET /works or /works.json
  def index
    @date_range = date_range_filter
    @works = Work.with_attached_fotos.with_attached_fotos_antes.with_attached_fotos_despues.order(fecha: :desc, id: :desc)
    @works = @date_range.apply(@works, :fecha)
    @works = @works.includes(inspections: { items: { fotos_attachments: :blob } })
    if WorkInspection::CATALOG.key?(params[:inspection_type])
      @works = @works.where(id: WorkInspection.where(template_key: params[:inspection_type], enabled: true).select(:work_id))
    end
    %i[planta area tag].each do |field|
      @works = @works.where("works.#{field} ILIKE ?", "%#{Work.sanitize_sql_like(params[field].to_s.strip)}%") if params[field].present?
    end
    if params[:inspection_state].present?
      @works = @works.select do |work|
        work.selected_inspections.any? do |inspection|
          (!WorkInspection::CATALOG.key?(params[:inspection_type]) || inspection.template_key == params[:inspection_type]) &&
            inspection.summary[:state] == params[:inspection_state]
        end
      end
    end
  end

  # GET /works/1 or /works/1.json
  def show
  end

  def email
  end

  def send_email
    @recipient = params[:recipient].to_s.strip
    recipients = params[:delivery] == "team" ? WorkMailer::TEAM_RECIPIENTS : @recipient.split(/[;,]/).map(&:strip).reject(&:blank?).uniq { |email| email.downcase }
    unless recipients.any? && recipients.size <= 20 && recipients.all? { |email| email.match?(URI::MailTo::EMAIL_REGEXP) && !email.match?(/[\r\n]/) }
      flash.now[:alert] = "Ingresa entre 1 y 20 correos válidos, separados por coma o punto y coma."
      return render :email, status: :unprocessable_entity
    end

    WorkMailer.technical_report(@work, recipient: recipients).deliver_now
    redirect_to @work, notice: "Informe enviado a #{recipients.join(', ')}.", status: :see_other
  rescue WorkMailer::PhotosTooLarge
    flash.now[:alert] = "Las fotos superan los 15 MB permitidos por envío. Reduce su tamaño antes de enviar el informe."
    render :email, status: :unprocessable_entity
  rescue StandardError => error
    Rails.logger.error("Work report email failed for work #{@work.id}: #{error.class}")
    flash.now[:alert] = "No se pudo confirmar el envío. Revisa el destinatario y vuelve a intentarlo más tarde."
    render :email, status: :service_unavailable
  end

  # GET /works/new
  def new
    @work = Work.new
  end

  # GET /works/1/edit
  def edit
  end

  # POST /works or /works.json
  def create
    @work = Work.new(work_params)

    respond_to do |format|
      if @work.save
        format.html { redirect_to @work, notice: "Informe técnico creado correctamente." }
        format.json { render :show, status: :created, location: @work }
      else
        format.html { render :new, status: :unprocessable_entity }
        format.json { render json: @work.errors, status: :unprocessable_entity }
      end
    end
  end

  # PATCH/PUT /works/1 or /works/1.json
  def update
    respond_to do |format|
      if @work.update(work_params)
        format.html { redirect_to @work, notice: "Informe técnico actualizado correctamente.", status: :see_other }
        format.json { render :show, status: :ok, location: @work }
      else
        format.html { render :edit, status: :unprocessable_entity }
        format.json { render json: @work.errors, status: :unprocessable_entity }
      end
    end
  end

  # DELETE /works/1 or /works/1.json
  def destroy
    @work.destroy!

    respond_to do |format|
      format.html { redirect_to works_path, notice: "Informe técnico eliminado correctamente.", status: :see_other }
      format.json { head :no_content }
    end
  end

  private
    # Use callbacks to share common setup or constraints between actions.
    def set_work
      @work = Work.includes(inspections: { items: { fotos_attachments: :blob } }).find(params.expect(:id))
    end

    # Only allow a list of trusted parameters through.
    def work_params
      attributes = params.expect(
        work: [
          :inspection_type, :fecha, :planta, :numero_cotizacion, :solicita, :supervisor,
          :hora_inicio, :hora_termino,
          :nombre, :area, :tag, :repuestos, :epp, :hallazgos, :observaciones,
          :seguridad,
          :descripcion,
          :personal,
          { fotos: [], fotos_antes: [], fotos_despues: [],
            inspections_attributes: [ [ :id, :template_key, :enabled,
              { items_attributes: [ [ :id, :position, :answer, :observations, { fotos_uploads: [] } ] ] } ] ] }
        ]
      )

      # New uploads supplement existing evidence, including historical photos.
      %i[fotos fotos_antes fotos_despues].each do |campo|
        uploads = Array(attributes.delete(campo)).reject(&:blank?)
        next if uploads.empty?

        attributes[campo] = (@work ? @work.public_send(campo).blobs.to_a : []) + uploads
      end
      attributes
    end
end
