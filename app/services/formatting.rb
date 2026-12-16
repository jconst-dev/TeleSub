module Formatting
  module_function

  # "R$ 1.234,56" from integer cents, without floats.
  def brl(cents)
    sign = cents.negative? ? "-" : ""
    whole, frac = cents.abs.divmod(100)
    "#{sign}R$ #{whole.to_s.reverse.scan(/\d{1,3}/).join('.').reverse},#{frac.to_s.rjust(2, '0')}"
  end
end
