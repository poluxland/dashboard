module HaverPareto
  def self.excluded?(label)
    key = I18n.transliterate(label.to_s).downcase.gsub(/[^a-z0-9]/, "")
    %w[iniciodeturno inicioturno cierredeturno cierreturno terminodeturno terminoturno aseo poweroff poweredoff].include?(key)
  end
end
