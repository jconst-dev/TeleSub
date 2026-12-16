require "test_helper"

class CustomersApiTest < ActionDispatch::IntegrationTest
  setup { sign_in(create_user(role: "attendant")) }

  def create_customer_via_api(attrs)
    api(:post, "/api/v1/customers", params: { customer: attrs })
  end

  test "age boundary: 17 rejected, 18 accepted (legacy age field)" do
    create_customer_via_api(name: "Menor", email: "menor@example.test", age: 17)
    assert_response :unprocessable_entity
    assert_equal "validation_failed", json.dig("error", "code")
    assert json.dig("error", "details", "fields", "age")
    create_customer_via_api(name: "Adulta", email: "adulta@example.test", age: 18)
    assert_response :created
  end

  test "birth date: birthday boundary, future dates and age derivation" do
    travel_to Time.zone.local(2026, 6, 15, 12) do
      create_customer_via_api(name: "Quase", email: "quase@example.test", birth_date: "2008-06-16")
      assert_response :unprocessable_entity
      create_customer_via_api(name: "Exata", email: "exata@example.test", birth_date: "2008-06-15")
      assert_response :created
      assert_equal 18, json["age"]
      assert_equal false, json["legacy_age"]
      create_customer_via_api(name: "Futuro", email: "futuro@example.test", birth_date: "2030-01-01")
      assert_response :unprocessable_entity
    end
  end

  test "leap-day birthday turns 18 on Mar 1 in non-leap years" do
    travel_to Time.zone.local(2026, 2, 28, 12) do
      create_customer_via_api(name: "Bissexto", email: "bis@example.test", birth_date: "2008-02-29")
      assert_response :unprocessable_entity
    end
    travel_to Time.zone.local(2026, 3, 1, 12) do
      create_customer_via_api(name: "Bissexto", email: "bis@example.test", birth_date: "2008-02-29")
      assert_response :created
    end
  end

  test "requires age or birth date" do
    create_customer_via_api(name: "Sem idade", email: "semidade@example.test")
    assert_response :unprocessable_entity
  end

  test "e-mail is normalized and unique regardless of case" do
    create_customer_via_api(name: "Ana", email: "  Ana@Example.TEST ", age: 30)
    assert_response :created
    assert_equal "ana@example.test", json["email"]
    create_customer_via_api(name: "Ana 2", email: "ANA@example.test", age: 30)
    assert_response :unprocessable_entity
    assert json.dig("error", "details", "fields", "email")
  end

  test "search, status filter and bounded pagination" do
    3.times { |i| create_customer(name: "Busca Alvo #{i}") }
    create_customer(name: "Outro Nome", status: "inactive")
    api(:get, "/api/v1/customers", params: { q: "alvo", per_page: 2 })
    assert_equal 2, json["data"].size
    assert_equal({ "page" => 1, "per_page" => 2, "total" => 3, "total_pages" => 2 }, json["meta"])
    api(:get, "/api/v1/customers", params: { status: "inactive" })
    assert(json["data"].all? { |c| c["status"] == "inactive" })
    api(:get, "/api/v1/customers", params: { per_page: 10_000 })
    assert_equal 100, json.dig("meta", "per_page")
    api(:get, "/api/v1/customers", params: { q: "%' OR 1=1 --" })
    assert_equal 0, json.dig("meta", "total")
  end

  test "optimistic locking rejects stale updates" do
    customer = create_customer
    api(:put, "/api/v1/customers/#{customer.id}", params: { customer: { name: "Primeira", lock_version: 0 } })
    assert_response :success
    api(:put, "/api/v1/customers/#{customer.id}", params: { customer: { name: "Segunda", lock_version: 0 } })
    assert_response :conflict
    assert_equal "stale_object", json.dig("error", "code")
  end

  test "customers with history are deactivated, not deleted; detail shows history" do
    customer = create_customer
    contract!(customer:, plan: create_plan)
    api(:delete, "/api/v1/customers/#{customer.id}")
    assert_response :conflict
    assert_equal "customer_has_history", json.dig("error", "code")
    api(:get, "/api/v1/customers/#{customer.id}")
    assert_equal 1, json["subscriptions"].size
    assert_equal 1, json["invoices"].size
    clean = create_customer
    api(:delete, "/api/v1/customers/#{clean.id}")
    assert_response :no_content
  end

  test "inactive customers cannot get new contracts" do
    customer = create_customer(status: "inactive")
    api(:post, "/api/v1/subscriptions", params: { customer_id: customer.id, plan_id: create_plan.id }, idempotency_key: new_key)
    assert_response :conflict
    assert_equal "customer_inactive", json.dig("error", "code")
  end
end
