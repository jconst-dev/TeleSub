require "test_helper"

class MoneyMathTest < ActiveSupport::TestCase
  test "rounds half up, symmetric for negatives" do
    assert_equal 3, MoneyMath.round_half_up(Rational(5, 2))
    assert_equal 2, MoneyMath.round_half_up(Rational(249, 100))
    assert_equal(-3, MoneyMath.round_half_up(Rational(-5, 2)))
    assert_equal 0, MoneyMath.round_half_up(0)
  end

  test "prorate table" do
    [
      [ 10_000, 15, 30, 5_000 ],
      [ 16_000, 15, 30, 8_000 ],
      [ 4_990, 10, 31, 1_610 ],   # 1609.677 -> 1610
      [ 1_000, 1, 3, 333 ],
      [ 1_000, 2, 3, 667 ],
      [ 999, 0, 28, 0 ],
      [ 999, 28, 28, 999 ]
    ].each do |amount, num, den, expected|
      assert_equal expected, MoneyMath.prorate(amount, num, den), "#{amount}*#{num}/#{den}"
    end
  end

  test "prorate rejects invalid ranges" do
    assert_raises(ArgumentError) { MoneyMath.prorate(100, 1, 0) }
    assert_raises(ArgumentError) { MoneyMath.prorate(100, 31, 30) }
    assert_raises(ArgumentError) { MoneyMath.prorate(100, -1, 30) }
  end

  test "percent in basis points" do
    assert_equal 1_000, MoneyMath.percent_of(10_000, 1_000)
    assert_equal 5, MoneyMath.percent_of(99, 505) # 4.9995 -> 5
  end

  test "parses decimal strings strictly" do
    assert_equal 4_990, MoneyMath.parse_cents("49.90")
    assert_equal 4_900, MoneyMath.parse_cents("49")
    assert_equal 4_950, MoneyMath.parse_cents("49.5")
    assert_equal 0, MoneyMath.parse_cents("0")
    assert_equal 123, MoneyMath.parse_cents(123)
    [ "49.999", "-1", "1e3", "NaN", "Infinity", "12,50", "", "10000000.00" ].each do |bad|
      assert_raises(ArgumentError, bad) { MoneyMath.parse_cents(bad) }
    end
    assert_raises(ArgumentError) { MoneyMath.parse_cents(49.9) }
  end

  test "valid_cents" do
    assert MoneyMath.valid_cents?(0)
    assert_not MoneyMath.valid_cents?(0, allow_zero: false)
    assert_not MoneyMath.valid_cents?(-1)
    assert_not MoneyMath.valid_cents?(MoneyMath::MAX_CENTS + 1)
    assert_not MoneyMath.valid_cents?(1.5)
  end

  test "formats BRL from cents without floats" do
    assert_equal "R$ 1.234,56", Formatting.brl(123_456)
    assert_equal "R$ 0,05", Formatting.brl(5)
    assert_equal "-R$ 30,00", Formatting.brl(-3_000)
  end
end
