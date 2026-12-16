require "test_helper"

# Catalog publishing rules: prices and pack compositions are versioned,
# never retroactive and never overlapping; only unused items can be deleted.
class CatalogAdminTest < ActiveSupport::TestCase
  setup do
    @actor = create_user(role: "admin")
    @today = Date.new(2026, 3, 10)
  end

  def at(&block) = travel_to(@today.in_time_zone.change(hour: 10), &block)

  def assert_domain_error(code, &block)
    error = assert_raises(DomainError, &block)
    assert_equal code, error.code
  end

  test "prices must be whole, non-negative cents within the BRL bound" do
    plan = create_plan(cents: 5_000)
    at do
      [ -1, 1.5, MoneyMath::MAX_CENTS + 1 ].each do |cents|
        assert_domain_error("invalid_price") do
          Catalog::Admin.publish_price!(plan, amount_cents: cents, starts_on: @today + 1, actor: @actor)
        end
      end
    end
    assert_equal 1, plan.price_versions.count
  end

  test "pack compositions cannot be retroactive or overlap a later version" do
    filmes = create_service(cents: 2_000)
    esportes = create_service(cents: 1_500)
    pack = create_pack(cents: 9_000, services: [ filmes ])
    at do
      assert_domain_error("retroactive_composition") do
        Catalog::Admin.publish_composition!(pack, service_ids: [ esportes.id ], starts_on: @today - 1, actor: @actor)
      end
      Catalog::Admin.publish_composition!(pack, service_ids: [ filmes.id, esportes.id ], starts_on: @today + 10, actor: @actor)
      assert_domain_error("composition_overlap") do
        Catalog::Admin.publish_composition!(pack, service_ids: [ esportes.id ], starts_on: @today + 5, actor: @actor)
      end
    end
    assert_equal 2, pack.pack_versions.count
  end

  test "an unused pack is deleted together with its compositions; a contracted one is not" do
    service = create_service(cents: 1_000)
    unused = at { Catalog::Admin.create!(Pack, attributes: { name: "Futuro", description: "Pacote futuro" }, price_cents: 5_000, actor: @actor, service_ids: [ service.id ], starts_on: @today + 5) }
    at { Catalog::Admin.destroy!(unused, actor: @actor) }
    assert_not Pack.exists?(unused.id)
    assert_equal 0, PackVersion.where(pack_id: unused.id).count

    used = create_pack(cents: 5_000, services: [ service ])
    contract!(pack: used, on: @today)
    at { assert_domain_error("item_referenced") { Catalog::Admin.destroy!(used, actor: @actor) } }
    at { assert_domain_error("item_referenced") { Catalog::Admin.destroy!(service, actor: @actor) } }
  end
end
