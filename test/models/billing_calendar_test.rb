require "test_helper"

class BillingCalendarTest < ActiveSupport::TestCase
  test "anchor on Jan 31 clamps to month end but keeps the anchor" do
    anchor = Date.new(2027, 1, 31)
    starts = (0..4).map { |i| BillingCalendar.period_start(anchor, i) }
    assert_equal [ Date.new(2027, 1, 31), Date.new(2027, 2, 28), Date.new(2027, 3, 31), Date.new(2027, 4, 30), Date.new(2027, 5, 31) ], starts
  end

  test "leap February" do
    anchor = Date.new(2028, 1, 31)
    assert_equal Date.new(2028, 2, 29), BillingCalendar.period_end(anchor, 0)
    assert_equal 29, BillingCalendar.days_in_period(anchor, 0) # Jan 31 -> Feb 29
    assert_equal 31, BillingCalendar.days_in_period(anchor, 1) # Feb 29 -> Mar 31
  end

  test "periods are contiguous and cover every day" do
    anchor = Date.new(2026, 8, 30)
    24.times do |i|
      assert_equal BillingCalendar.period_end(anchor, i), BillingCalendar.period_start(anchor, i + 1)
    end
  end

  test "index_for finds the containing period" do
    anchor = Date.new(2027, 1, 31)
    assert_equal 0, BillingCalendar.index_for(anchor, Date.new(2027, 1, 31))
    assert_equal 0, BillingCalendar.index_for(anchor, Date.new(2027, 2, 27))
    assert_equal 1, BillingCalendar.index_for(anchor, Date.new(2027, 2, 28))
    assert_equal 2, BillingCalendar.index_for(anchor, Date.new(2027, 3, 31))
    assert_equal 13, BillingCalendar.index_for(anchor, Date.new(2028, 2, 29))
    assert_raises(ArgumentError) { BillingCalendar.index_for(anchor, Date.new(2027, 1, 30)) }
  end
end
