require "test_helper"

# Guards against N+1 queries: listing 3 or 12 records must cost the same
# number of SQL statements.
class QueryBudgetTest < ActionDispatch::IntegrationTest
  setup do
    @plan = create_plan
    @pack = create_pack(services: [ create_service, create_service ])
    sign_in(create_user(role: "admin"))
  end

  def queries_for(path, params = {})
    count = 0
    counter = ->(*, payload) { count += 1 unless payload[:name].in?(%w[SCHEMA TRANSACTION]) || payload[:cached] }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { api(:get, path, params:) }
    assert_response :success
    count
  end

  def add_contracts(n)
    n.times { |i| contract!(plan: i.even? ? @plan : nil, pack: i.odd? ? @pack : nil, extras: [ create_service ], on: Date.new(2026, 3, 10)) }
  end

  test "list endpoints use a constant number of queries" do
    paths = { "/api/v1/subscriptions" => {}, "/api/v1/invoices" => {}, "/api/v1/customers" => {},
              "/api/v1/packs" => {}, "/api/v1/plans" => {}, "/api/v1/payments" => {} }
    add_contracts(3)
    small = paths.to_h { |p, q| [ p, queries_for(p, q) ] }
    add_contracts(9)
    create_pack(services: [ create_service ])
    large = paths.to_h { |p, q| [ p, queries_for(p, q) ] }
    assert_equal small, large
  end
end
