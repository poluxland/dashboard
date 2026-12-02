class DateRangeFilter
  attr_reader :from, :to, :error

  def initialize(from, to, max_days: nil)
    @requested = from.present? || to.present?
    return unless requested?

    @from = parse(from)
    @to = parse(to)
    @error = if !@from || !@to
      "Selecciona fechas Desde y Hasta válidas."
    elsif @from > @to
      "La fecha Desde debe ser anterior o igual a la fecha Hasta."
    elsif max_days && (@to - @from + 1) > max_days
      "Selecciona un período de hasta #{max_days} días."
    end
  end

  def requested?
    @requested
  end

  def range
    from..to if requested? && !error
  end

  def apply(scope, column)
    return scope.none if error
    return scope unless requested?

    scope.where(column => range)
  end

  def query
    range ? { from: from, to: to } : {}
  end

  private

  def parse(value)
    Date.iso8601(value) if value.is_a?(String) && value.match?(/\A[1-9]\d{3}-\d{2}-\d{2}\z/)
  rescue Date::Error
    nil
  end
end
