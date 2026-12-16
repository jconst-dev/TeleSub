require "test_helper"

class QuoteAndSelectionTest < ActiveSupport::TestCase
  setup do
    @filmes = create_service(name: "Filmes", cents: 2_000)
    @esportes = create_service(name: "Esportes", cents: 1_550)
    @plan = create_plan(name: "Básico", cents: 4_990)
    @pack = create_pack(name: "Família", cents: 8_000, services: [ @filmes ])
    @today = Date.new(2026, 3, 10)
  end

  def quote(**args) = QuoteService.call(plan_id: nil, pack_id: nil, extra_ids: [], on: @today, **args)

  def assert_domain_error(code, &block)
    error = assert_raises(DomainError, &block)
    assert_equal code, error.code
    error
  end

  test "plan only and pack only both quote (legacy pack-only crash fixed)" do
    assert_equal 4_990, quote(plan_id: @plan.id).breakdown.total_cents
    assert_equal 8_000, quote(pack_id: @pack.id).breakdown.total_cents
  end

  test "both or neither are rejected explicitly" do
    assert_domain_error("plan_xor_pack") { quote(plan_id: @plan.id, pack_id: @pack.id) }
    assert_domain_error("plan_xor_pack") { quote }
  end

  test "repeated extras are normalized and charged once (legacy double charge fixed)" do
    q = quote(plan_id: @plan.id, extra_ids: [ @esportes.id, @esportes.id.to_s ])
    assert_equal 4_990 + 1_550, q.breakdown.total_cents
    assert_equal [ @esportes.id ], q.selection.duplicate_extra_ids
  end

  test "unknown extras are rejected explicitly (legacy silent ignore fixed)" do
    error = assert_domain_error("unknown_extras") { quote(plan_id: @plan.id, extra_ids: [ 999_999 ]) }
    assert_equal [ 999_999 ], error.details[:ids]
    assert_domain_error("invalid_extras") { quote(plan_id: @plan.id, extra_ids: [ "abc" ]) }
  end

  test "extras already in the pack are not charged and are reported as redundant" do
    q = quote(pack_id: @pack.id, extra_ids: [ @filmes.id, @esportes.id ])
    assert_equal 8_000 + 1_550, q.breakdown.total_cents
    assert_equal [ { id: @filmes.id, name: "Filmes" } ], q.selection.redundant_extras
  end

  test "archived or not-yet-priced items are not contractable" do
    @esportes.update!(status: "archived")
    assert_domain_error("unavailable_item") { quote(plan_id: @plan.id, extra_ids: [ @esportes.id ]) }
    future = create_plan(starts_on: Date.new(2026, 4, 1))
    assert_domain_error("unavailable_item") { quote(plan_id: future.id) }
    assert_domain_error("unknown_plan") { quote(plan_id: 0) }
  end

  test "too many extras are rejected" do
    assert_domain_error("too_many_extras") { quote(plan_id: @plan.id, extra_ids: (1..31).to_a) }
  end

  test "discount codes: valid, unknown and expired" do
    Discount.create!(code: "BEMVINDO", name: "Boas-vindas", kind: "percent", percent_bp: 1_000, starts_on: Date.new(2026, 1, 1), ends_on: Date.new(2026, 4, 1))
    q = quote(plan_id: @plan.id, discount_code: "bemvindo")
    assert_equal 499, q.breakdown.discount_cents
    assert_domain_error("unknown_discount") { quote(plan_id: @plan.id, discount_code: "NOPE") }
    assert_domain_error("discount_not_valid") { QuoteService.call(plan_id: @plan.id, pack_id: nil, extra_ids: [], discount_code: "BEMVINDO", on: Date.new(2026, 4, 1)) }
  end

  test "fingerprint changes when a price version changes" do
    before = quote(plan_id: @plan.id).fingerprint
    assert_equal before, quote(plan_id: @plan.id).fingerprint
    travel_to(Time.zone.local(2026, 3, 10, 9)) { Catalog::Admin.publish_price!(@plan, amount_cents: 5_990, starts_on: @today, actor: nil) }
    assert_not_equal before, quote(plan_id: @plan.id).fingerprint
  end
end
