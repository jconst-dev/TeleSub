# Monthly cycles computed from a fixed anchor date. Period n covers
# [anchor >> n, anchor >> (n + 1)). Date#>> clamps to the last day of short
# months (Jan 31 >> 1 = Feb 28/29) while later periods are still computed from
# the original anchor, so the 31st is never lost.
module BillingCalendar
  module_function

  def period_start(anchor, index) = anchor >> index

  def period_end(anchor, index) = anchor >> (index + 1)

  def period(anchor, index) = [ period_start(anchor, index), period_end(anchor, index) ]

  def days_in_period(anchor, index) = (period_end(anchor, index) - period_start(anchor, index)).to_i

  # Index of the period containing date (date must be on or after anchor).
  def index_for(anchor, date)
    raise ArgumentError, "date before anchor" if date < anchor

    index = (date.year - anchor.year) * 12 + (date.month - anchor.month)
    index -= 1 while index.positive? && period_start(anchor, index) > date
    index += 1 while period_end(anchor, index) <= date
    index
  end
end
