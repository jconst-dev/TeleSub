# Single source for "now" and the commercial date. Tests freeze it with
# ActiveSupport::Testing::TimeHelpers#travel_to.
module Clock
  module_function

  def now = Time.current

  def today = Time.zone.today
end
