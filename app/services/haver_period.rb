class HaverPeriod
  OPTIONS = { "7" => "Últimos 7 días", "week" => "Semana anterior", "30" => "Últimos 30 días",
              "month" => "Mes actual", "previous" => "Mes anterior", "year" => "Año actual", "all" => "Todo" }.freeze

  def self.range(key, model)
    today = Time.current.in_time_zone("America/Santiago").to_date
    scope = model.where(date: ..today)
    case key
    when "7", "30"
      last = scope.maximum(:date) || today
      (last - (key.to_i - 1))..last
    when "week" then today.prev_week(:monday)..(today.beginning_of_week(:monday) - 1)
    when "month" then today.beginning_of_month..today
    when "previous" then today.prev_month.all_month
    when "year" then today.beginning_of_year..today
    when "all" then (scope.minimum(:date) || today)..(scope.maximum(:date) || today)
    end
  end
end
