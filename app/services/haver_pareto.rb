module HaverPareto
  def self.per_shift(causes, shifts)
    return [] unless shifts.positive?

    causes.map { |cause| cause.merge(minutes: cause[:minutes].fdiv(shifts)) }
  end

  def self.excluded?(label)
    key = I18n.transliterate(label.to_s).downcase.gsub(/[^a-z0-9]/, "")
    %w[iniciodeturno inicioturno cierredeturno cierreturno terminodeturno terminoturno aseo poweroff poweredoff].include?(key)
  end
end
