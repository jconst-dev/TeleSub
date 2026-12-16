require "test_helper"
require Rails.root.join("lib/demo_seed")

class DemoSeedTest < ActiveSupport::TestCase
  test "demo data is fictitious, idempotent and financially consistent" do
    travel_to Time.zone.local(2026, 6, 15, 10) do
      capture_io { DemoSeed.run(password: "demo-password-123") }
      counts = [ Customer.count, Subscription.count, Invoice.count, User.count ]
      capture_io { DemoSeed.run(password: "demo-password-123") }
      assert_equal counts, [ Customer.count, Subscription.count, Invoice.count, User.count ]
    end
    assert(Customer.pluck(:email).all? { |e| e.end_with?(".test") })
    assert(User.pluck(:email).all? { |e| e.end_with?(".test") })
    assert(Customer.pluck(:name).all? { |n| n.include?("(demo)") })
    Invoice.includes(:items).find_each do |invoice|
      assert_equal invoice.total_cents, invoice.items.sum(&:amount_cents), "invoice #{invoice.number} lines must add up"
    end
  end
end
