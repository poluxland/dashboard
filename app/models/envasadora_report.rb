class EnvasadoraReport < ApplicationRecord
  CEMENTS = [ "Especial", "Extra", "Ultra", "S3300", "S4200", "Plus", "S3300 (AR)", "HPM", "Extramix" ].freeze
  SHIFTS = { "TM" => "Turno Mañana", "TT" => "Turno Tarde", "TN" => "Turno Noche" }.freeze
  HOUR_FIELDS = %w[horas_haver horas_vento horas_bigbag].freeze
  BROKEN_BAG_FIELDS = { "sacos_rotos_haver" => "Sacos rotos Haver", "sacos_rotos_vento" => "Sacos rotos Ventomatic", "bigbags_rotos" => "Bigbags rotos" }.freeze
  HAVER_QUALITY_FIELDS = {
    "sacos_rotos_haver" => "Sacos rotos Haver",
    "sacos_no_reconocidos_haver" => "Sacos no reconocidos Haver",
    "sacos_descartados_haver" => "Sacos descartados Haver"
  }.freeze
  BAG_FIELDS = BROKEN_BAG_FIELDS.merge(HAVER_QUALITY_FIELDS).merge(
    "sacos_no_reconocidos_vento" => "Sacos no reconocidos Ventomatic",
    "sacos_descartados_vento" => "Sacos descartados Ventomatic"
  ).freeze
  GROUPS = JSON.parse(Rails.root.join("config/envasadora_fields.json").read).freeze
  FIELDS = GROUPS.values.flatten.freeze
  SILOS = {
    19 => { readings: %w[silo19a silo19b], height: 30, factor: 100 },
    20 => { readings: %w[silo20a silo20b], height: 30, factor: 100 },
    21 => { readings: %w[silo21a silo21b], height: 30, factor: 100 },
    22 => { readings: %w[silo22a silo22b], height: 30, factor: 100 },
    27 => { readings: %w[silo27], height: 30, factor: 460 },
    28 => { readings: %w[silo28], height: 20, factor: 100 }
  }.freeze
  HOPPERS = [
    [ "Silo 28 calle 5", "tolvacalle5", "otros", 150 ],
    [ "Silos 3000 tolva 1", "silos3000tolva1", "ns30001", 150 ],
    [ "Silos 3000 tolva 4", "silos3000tolva4", "ns30002", 75 ],
    [ "Silos 3000 tolva 5", "silos3000tolva5", "ns30003", 75 ],
    [ "Bigbag 1", "silosbigbag1", "nbb1", 150 ],
    [ "Bigbag 2", "silosbigbag2", "nbb2", 150 ],
    [ "Vento 1", "silosvento1", "nvento1", 150 ],
    [ "Vento 2", "silovento2", "nvento2", 150 ],
    [ "Vento 3", "silovento3", "nvento3", 150 ]
  ].freeze
  FLOOR = { "Extra" => %w[extrsacos extra_sacos_soluble bigbagextra bigbagextra1 bigbagextra1350], "Ultra" => %w[bigbag_extra_retiro], "Especial" => %w[especialsacos especial_sacos_soluble bigbagespecial], "S4200" => %w[bigbagsuper], "Plus" => %w[bigbagplus] }.freeze
  INTERNAL_RECIPIENTS = %w[
    claudio.villanueva@msindustrial.cl
    jose.jerez@msindustrial.cl
    fernando.gonzalez@msindustrial.cl
  ].freeze
  RECIPIENTS = JSON.parse(Rails.root.join("config/envasadora_recipients.json").read).freeze
  REQUIRED_NUMERIC_FIELDS = (FIELDS.select { |field| field["kind"] == "number" }.map { |field| field["name"] } +
                             SILOS.values.flat_map { |silo| silo[:readings] }).freeze
  SILO_CEMENT_FIELDS = SILOS.keys.map { |id| "silo#{id}_cement" }.freeze
  INPUT_FIELDS = (FIELDS.map { |f| f.fetch("name") } + SILOS.values.flat_map { |s| s[:readings] } + SILO_CEMENT_FIELDS + BAG_FIELDS.keys + %w[date turno observations]).freeze

  DECIMAL_FIELDS = (SILOS.values.flat_map { |silo| silo[:readings] } +
    GROUPS.values_at("Stock", "Despacho").flatten.map { |field| field["name"] } +
    %w[horas_haver horas_vento horas_bigbag]).freeze

  %w[s28c3op s28c4op s28c5op s27c6op s30c1op s30c4op s30c5op].each do |field|
    attribute field, :string, default: "Operativa"
  end
  {
    s28c3cemento: "Ultra", s28c4cemento: "Ultra", s28c5cemento: "Ultra",
    s27c7cemento: "Especial", s30c1cemento: "Extra",
    s30c4cemento: "Ultra", s30c5cemento: "Ultra"
  }.each do |field, cement|
    attribute field, :string, default: cement
  end

  # Unit counts remain whole; measurements, hours and tonnages may have decimals.
  validate :whole_number_inputs
  validates(*BAG_FIELDS.keys, numericality: { only_integer: true, greater_than_or_equal_to: 0 }, allow_nil: true)

  validates :date, :author_email, presence: true
  validates :turno, inclusion: { in: SHIFTS.keys }
  SILOS.each do |id, silo|
    validates "silo#{id}_cement", inclusion: { in: CEMENTS }
    validates(*silo[:readings], numericality: { greater_than_or_equal_to: 0, less_than_or_equal_to: silo[:height] })
  end
  FIELDS.each do |field|
    if field["choices"]
      validates field["name"], inclusion: { in: field["choices"] }, allow_blank: field["choices"].first.is_a?(String)
    elsif field["kind"] == "number"
      validates field["name"], numericality: { greater_than_or_equal_to: 0 }
    else
      validates field["name"], length: { maximum: 2000 }
    end
  end
  HOPPERS.each do |_label, cement, level, _capacity|
    validates cement, presence: true, if: -> { public_send(level).to_d.positive? }
  end
  validates :observations, length: { maximum: 10000 }
  validates(*HOUR_FIELDS, numericality: { greater_than_or_equal_to: 0, less_than_or_equal_to: :hours_limit })

  def hours_limit
    EnvasadoraShiftSchedule.hours(date, turno)
  end

  def silo_tons(id)
    silo = SILOS.fetch(id)
    (silo[:height] - silo[:readings].sum { |field| public_send(field) } / silo[:readings].size) * silo[:factor]
  end

  def inventory
    CEMENTS.to_h do |cement|
      silo = SILOS.keys.select { |id| public_send("silo#{id}_cement") == cement }.sum { |id| silo_tons(id) }
      floor = FLOOR.fetch(cement, []).sum { |field| public_send(field) }
      [ cement, { silo: silo, floor: floor, total: silo + floor } ]
    end
  end

  def total_tons
    inventory.values.sum { |row| row[:total] }
  end

  def historical?
    source_fingerprint.present?
  end

  def correct_historical_hours!(field, value, reason:)
    raise ArgumentError, "El campo debe corresponder a horas de un histórico." unless historical? && HOUR_FIELDS.include?(field)
    number = BigDecimal(value.to_s)
    raise ArgumentError, "Las horas deben estar entre 0 y #{hours_limit}." unless number.finite? && number >= 0 && number <= hours_limit
    raise ArgumentError, "Debes indicar el motivo de la corrección." if reason.blank?

    with_lock do
      next if public_send(field) == number && !source_data.fetch("invalid_fields", []).include?(field)
      data = source_data.deep_dup
      data["corrections"] ||= []
      data["corrections"] << { "field" => field, "previous" => public_send(field).to_s("F"), "value" => number.to_s("F"), "reason" => reason, "at" => Time.current.iso8601 }
      data["present_fields"] = (data.fetch("present_fields", []) + [ field ]).uniq
      data["invalid_fields"] = data.fetch("invalid_fields", []) - [ field ]
      label = { "horas_haver" => "Horas Haver", "horas_vento" => "Horas Vento", "horas_bigbag" => "Horas Bigbag" }.fetch(field)
      data["issues"] = data.fetch("issues", []).reject { |issue| issue.downcase.start_with?("#{label.downcase}:", "#{field.humanize.downcase} ") }
      # A targeted correction must not rewrite unrelated legacy source values.
      update_columns(field => number, "source_data" => data, "updated_at" => Time.current)
    end
  end

  def value_for_analytics(field)
    if historical?
      return unless source_data.fetch("present_fields", []).include?(field)
      return if source_data.fetch("invalid_fields", []).include?(field)
    end
    public_send(field)
  end

  def inventory_for_display
    if historical?
      fields = SILOS.values.flat_map { |silo| silo[:readings] } + FLOOR.values.flatten
      return if (fields - source_data.fetch("present_fields", [])).any?
      return if (fields & source_data.fetch("invalid_fields", [])).any?
    end
    total_tons
  end

  # A stock snapshot is never added to another shift's snapshot.
  def daily_reports
    earlier = SHIFTS.keys.take(SHIFTS.keys.index(turno))
    reports = self.class.where(date: date, turno: earlier).where("created_at <= ?", created_at).order(:created_at, :id).index_by(&:turno)
    reports.merge(turno => self)
  end

  def whole_number_inputs
    numeric_fields = FIELDS.select { |field| field["kind"] == "number" }.map { |field| field["name"] } + SILOS.values.flat_map { |silo| silo[:readings] }
    (numeric_fields - DECIMAL_FIELDS).each do |field|
      next unless new_record? || will_save_change_to_attribute?(field)

      value = public_send(field)
      errors.add(field, "debe ser un número entero") if value.is_a?(Numeric) && value != value.to_i
    end
  end

  def recipients
    result = RECIPIENTS.dup
    result << "helmut.brandau@meloncementos.cl" if created_at&.in_time_zone("America/Santiago")&.hour&.between?(5, 9)
    result
  end
end
