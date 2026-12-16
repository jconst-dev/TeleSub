require "test_helper"

class CatalogApiTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.zone.local(2026, 3, 10, 9)
    sign_in(create_user(role: "admin"))
  end

  teardown { travel_back }

  test "creates items with decimal-string prices and rejects floats or bad precision" do
    api(:post, "/api/v1/plans", params: { plan: { name: "Essencial", description: "Básico" }, price: "49.90" })
    assert_response :created
    assert_equal({ "cents" => 4_990, "currency" => "BRL" }, json["price"])
    api(:post, "/api/v1/plans", params: { plan: { name: "Ruim" }, price: "49.999" })
    assert_response :unprocessable_entity
    api(:post, "/api/v1/plans", params: { plan: { name: "Ruim" }, price: "-1" })
    assert_response :unprocessable_entity
    api(:post, "/api/v1/plans", params: { plan: { name: "essencial" }, price: "10" })
    assert_response :unprocessable_entity
  end

  test "pack composition rejects duplicates, unknown and archived services" do
    s1 = create_service
    s2 = create_service
    s2.update!(status: "archived")
    api(:post, "/api/v1/packs", params: { pack: { name: "Dup", description: "d" }, price: "10", service_ids: [ s1.id, s1.id ] })
    assert_response :unprocessable_entity
    assert_equal "duplicate_services", json.dig("error", "code")
    api(:post, "/api/v1/packs", params: { pack: { name: "Arq", description: "d" }, price: "10", service_ids: [ s2.id ] })
    assert_equal "unavailable_item", json.dig("error", "code")
    api(:post, "/api/v1/packs", params: { pack: { name: "Desc", description: "d" }, price: "10", service_ids: [ 999_999 ] })
    assert_equal "unknown_extras", json.dig("error", "code")
    api(:post, "/api/v1/packs", params: { pack: { name: "Ok", description: "d" }, price: "10", service_ids: [ s1.id ] })
    assert_response :created
    assert_equal [ s1.id ], json["services"].map { |s| s["id"] }
  end

  test "a new price version does not change existing contracts" do
    plan = create_plan(cents: 10_000)
    sub = contract!(plan:, on: Date.new(2026, 3, 10))
    api(:post, "/api/v1/plans/#{plan.id}/prices", params: { price: "160.00", starts_on: "2026-03-10" })
    assert_response :created
    assert_equal 16_000, json.dig("price", "cents")
    assert_equal 2, json["price_versions"].size
    assert_equal "2026-03-10", json["price_versions"].first["ends_on"]
    assert_equal 10_000, sub.reload.recurring_cents
  end

  test "prices cannot be retroactive or overlap the open version's start" do
    plan = create_plan(cents: 10_000)
    api(:post, "/api/v1/plans/#{plan.id}/prices", params: { price: "1.00", starts_on: "2026-03-09" })
    assert_equal "retroactive_price", json.dig("error", "code")
    api(:post, "/api/v1/plans/#{plan.id}/prices", params: { price: "1.00", starts_on: "2026-04-01" })
    assert_response :created
    api(:post, "/api/v1/plans/#{plan.id}/prices", params: { price: "2.00", starts_on: "2026-03-20" })
    assert_response :conflict
    assert_equal "price_overlap", json.dig("error", "code")
  end

  test "future price takes effect on its date" do
    plan = create_plan(cents: 10_000)
    api(:post, "/api/v1/plans/#{plan.id}/prices", params: { price: "120.00", starts_on: "2026-04-01" })
    api(:get, "/api/v1/plans/#{plan.id}")
    assert_equal 10_000, json.dig("price", "cents")
    travel_to Time.zone.local(2026, 4, 1, 9) do
      sign_in(create_user(role: "admin")) # the earlier session idled out
      api(:get, "/api/v1/plans/#{plan.id}")
      assert_equal 12_000, json.dig("price", "cents")
    end
  end

  test "pack composition versions keep old contracts' snapshot" do
    s1 = create_service(name: "Canal Um", category: "channel")
    s2 = create_service(name: "Canal Dois", category: "channel")
    pack = create_pack(services: [ s1 ])
    sub = contract!(pack:, on: Date.new(2026, 3, 10))
    api(:post, "/api/v1/packs/#{pack.id}/compositions", params: { service_ids: [ s1.id, s2.id ], starts_on: "2026-03-11" })
    assert_response :created
    assert_equal 2, json["compositions"].size
    assert_equal [ s1.id ], sub.reload.base_item.included_service_ids
  end

  test "archived items cannot be contracted; referenced items cannot be deleted" do
    plan = create_plan
    contract!(plan:)
    api(:delete, "/api/v1/plans/#{plan.id}")
    assert_response :conflict
    assert_equal "item_referenced", json.dig("error", "code")
    api(:post, "/api/v1/plans/#{plan.id}/archive")
    assert_equal "archived", json["status"]
    api(:post, "/api/v1/quote", params: { plan_id: plan.id })
    assert_response :unprocessable_entity
    assert_equal "unavailable_item", json.dig("error", "code")
    api(:post, "/api/v1/plans/#{plan.id}/restore")
    assert_equal "active", json["status"]
  end

  test "unreferenced item with only future prices can be deleted" do
    api(:post, "/api/v1/services", params: { service: { name: "Temporário", category: "addon" }, price: "5.00" })
    id = json["id"]
    api(:delete, "/api/v1/services/#{id}")
    assert_response :conflict # its price is already in effect today
    travel_to Time.zone.local(2026, 3, 10, 9)
    plan = SubscriptionPlan.create!(name: "Futuro")
    plan.price_versions.create!(amount_cents: 100, starts_on: Date.new(2026, 5, 1), source: "seed")
    api(:delete, "/api/v1/plans/#{plan.id}")
    assert_response :no_content
  end

  test "catalog changes are audited" do
    api(:post, "/api/v1/services", params: { service: { name: "Auditado", category: "channel" }, price: "7.00" })
    assert AuditEvent.where(action: "catalog.created", target_id: json["id"], target_type: "AdditionalService").exists?
  end

  test "updates require the current lock_version" do
    plan = create_plan
    api(:put, "/api/v1/plans/#{plan.id}", params: { plan: { description: "Nova", lock_version: plan.lock_version } })
    assert_response :success
    api(:put, "/api/v1/plans/#{plan.id}", params: { plan: { description: "Velha", lock_version: plan.lock_version } })
    assert_response :conflict
  end
end
