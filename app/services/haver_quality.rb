module HaverQuality
  private

  def ratio(numerator, denominator)
    numerator / denominator.to_f if numerator && denominator && denominator.positive?
  end

  def calculate_oee(availability, performance, quality)
    availability && performance && quality ? availability * performance * quality / 10_000 : nil
  end

  def bag_metrics(quantities)
    counts = quantities.transform_values { |values| values.compact.sum if values.any? { |value| !value.nil? } }
    missing_quality = quantities[:broken_bags].zip(quantities[:discarded_bags]).count { |broken, discarded| broken.nil? || discarded.nil? }
    losses = counts.values_at(:broken_bags, :discarded_bags).compact
    total = losses.sum if losses.any?
    loss_rate = ratio(total, counts[:good_bags])&.*(100) if missing_quality.zero? && quantities[:good_bags].none?(&:nil?)
    broken_rate = ratio(counts[:broken_bags], counts[:good_bags])&.*(100) if quantities[:broken_bags].none?(&:nil?) && quantities[:good_bags].none?(&:nil?)
    discarded_rate = ratio(counts[:discarded_bags], counts[:good_bags])&.*(100) if quantities[:discarded_bags].none?(&:nil?) && quantities[:good_bags].none?(&:nil?)
    counts.merge(total_haver: total, quality: loss_rate && 100 - loss_rate,
      broken: broken_rate, discarded: discarded_rate,
      missing_broken: quantities[:broken_bags].count(nil),
      missing_unrecognized: quantities[:unrecognized_bags].count(nil),
      missing_quality: missing_quality)
  end
end
