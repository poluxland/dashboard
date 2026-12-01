class SopladoDashboard
  attr_reader :count, :series, :excluded, :jetin_totals, :jetin_periods, :from_time, :to_time

  def initialize(from:, to:)
    zone = Time.find_zone!(Soplado::ZONE)
    @series = Soplado::MEASUREMENTS.keys.index_with { [] }
    @excluded = 0
    @jetin_totals = Hash.new(0)
    periods = Hash.new { |hash, date| hash[date] = Hash.new(0) }
    monthly = (to - from).to_i >= 35
    @from_time = from.in_time_zone(zone)
    @to_time = to.next_day.in_time_zone(zone)
    rows = Soplado.where(fecha: @from_time...@to_time)
      .order(:fecha, :id).pluck(:fecha, :jetin, *Soplado::MEASUREMENTS.keys)
    @count = rows.size

    rows.each do |timestamp, jetin, *values|
      local_date = timestamp.in_time_zone(zone).to_date
      bucket = monthly ? local_date.beginning_of_month : local_date
      @jetin_totals[jetin] += 1
      periods[bucket][jetin] += 1
      Soplado::MEASUREMENTS.each_with_index do |(field, (_, _, range)), index|
        value = values[index]
        next if value.nil?

        if range.cover?(value)
          @series.fetch(field) << [ timestamp.to_i * 1000, value ]
        else
          @excluded += 1
        end
      end
    end

    format = monthly ? "%m/%Y" : "%d/%m"
    @jetin_periods = periods.sort.map do |date, counts|
      [ date.strftime(format), counts[true], counts[false], counts[nil] ]
    end
  end

  def jetin_usage
    reported = jetin_totals[true] + jetin_totals[false]
    jetin_totals[true].fdiv(reported) * 100 if reported.positive?
  end
end
