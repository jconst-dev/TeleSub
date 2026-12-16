# Integer-cent arithmetic. Every rounding in the system goes through here so
# that the half-up rule is applied per line and never on floats.
module MoneyMath
  MAX_CENTS = 10_000_000 # R$ 100.000,00 per catalog price or line
  CURRENCY = "BRL".freeze

  module_function

  # Rounds a Rational amount of cents half-up (away from zero for negatives,
  # which keeps credits symmetric with charges).
  def round_half_up(value)
    value = value.to_r
    sign = value.negative? ? -1 : 1
    sign * (value.abs + Rational(1, 2)).floor
  end

  def prorate(amount_cents, numerator_days, denominator_days)
    raise ArgumentError, "denominator must be positive" unless denominator_days.positive?
    raise ArgumentError, "numerator out of range" unless (0..denominator_days).cover?(numerator_days)

    round_half_up(Rational(amount_cents * numerator_days, denominator_days))
  end

  def percent_of(amount_cents, basis_points)
    round_half_up(Rational(amount_cents * basis_points, 10_000))
  end

  # Parses a decimal string such as "49.90" into cents. Rejects floats,
  # NaN, exponents, more than two decimals and out-of-range values.
  def parse_cents(input)
    return input if input.is_a?(Integer)
    raise ArgumentError, "amount must be a decimal string or integer cents" unless input.is_a?(String)

    text = input.strip
    raise ArgumentError, "invalid amount format" unless text.match?(/\A\d{1,7}(\.\d{1,2})?\z/)

    whole, fraction = text.split(".")
    whole.to_i * 100 + (fraction.to_s + "00")[0, 2].to_i
  end

  def valid_cents?(value, allow_zero: true)
    value.is_a?(Integer) && value <= MAX_CENTS && (allow_zero ? value >= 0 : value.positive?)
  end
end
