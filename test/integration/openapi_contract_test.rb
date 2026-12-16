require "test_helper"

class OpenapiContractTest < ActionDispatch::IntegrationTest
  def assert_matches_schema(name, value)
    errors = OpenapiContract.errors_for(value, OpenapiContract.schema(name))
    assert_empty errors, "#{name} contract violations:\n#{errors.first(10).join("\n")}"
  end

  test "every API route is documented and every documented operation exists" do
    routes = Rails.application.routes.routes.filter_map do |r|
      path = r.path.spec.to_s.delete_suffix("(.:format)")
      next unless path.start_with?("/api/v1/")

      verb = r.verb == "PATCH" ? "PUT" : r.verb # Rails' PATCH alias of update is documented as PUT
      [ verb, path.delete_prefix("/api/v1").gsub(/:(\w+)/, '{\1}') ]
    end.uniq.sort
    documented = OpenapiContract::SPEC["paths"].flat_map do |path, ops|
      ops.keys.reject { |k| k == "parameters" }.map { |verb| [ verb.upcase, path ] }
    end.uniq.sort
    assert_equal [], routes - documented, "routes missing from docs/openapi.yaml"
    assert_equal [], documented - routes, "documented operations without a route"
  end

  test "responses match the documented schemas" do
    travel_to Time.zone.local(2026, 3, 10, 10) do
      admin = create_user(role: "admin")
      plan = create_plan(cents: 4_990)
      service = create_service
      pack = create_pack(services: [ service ])
      customer = create_customer
      sign_in(admin)
      assert_matches_schema("SessionInfo", (api(:get, "/api/v1/auth/session")))
      assert_matches_schema("Customer", api(:get, "/api/v1/customers/#{customer.id}"))
      assert_matches_schema("CatalogItem", api(:get, "/api/v1/packs/#{pack.id}"))
      assert_matches_schema("CatalogItem", api(:get, "/api/v1/plans/#{plan.id}"))
      assert_matches_schema("Quote", api(:post, "/api/v1/quote", params: { plan_id: plan.id, extra_ids: [ service.id ] }))
      sub = api(:post, "/api/v1/subscriptions", params: { customer_id: customer.id, plan_id: plan.id, extra_ids: [ service.id ] }, idempotency_key: new_key)
      assert_matches_schema("Subscription", sub)
      page = api(:get, "/api/v1/subscriptions")
      assert_matches_schema("PageMeta", page["meta"])
      page["data"].each { |s| assert_matches_schema("SubscriptionSummary", s) }
      invoice = api(:get, "/api/v1/invoices/#{Invoice.last.id}")
      assert_matches_schema("Invoice", invoice)
      payment = api(:post, "/api/v1/invoices/#{invoice['id']}/pay", params: { outcome: "succeeded", amount_cents: invoice.dig("total", "cents") }, idempotency_key: new_key)
      assert_matches_schema("Payment", payment)
      assert_matches_schema("Settings", api(:get, "/api/v1/admin/settings"))
      assert_matches_schema("ReportSummary", api(:get, "/api/v1/reports/summary"))
      api(:get, "/api/v1/admin/audit_events")["data"].each { |e| assert_matches_schema("AuditEvent", e) }
      api(:get, "/api/v1/users")["data"].each { |u| assert_matches_schema("User", u) }
      assert_matches_schema("Error", api(:get, "/api/v1/customers/0"))
    end
  end

  test "customer notification payloads match" do
    user = create_user(role: "customer")
    contract!(customer: user.customer, plan: create_plan)
    sign_in(user)
    api(:get, "/api/v1/notifications")["data"].each { |n| assert_matches_schema("Notification", n) }
  end
end
