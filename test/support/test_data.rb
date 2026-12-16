# Builders for fictitious test data. Catalog prices are created directly as
# `seed` versions so tests can place them in the past.
module TestData
  PASSWORD = "senha-de-teste-segura".freeze
  CATALOG_START = Date.new(2026, 1, 1)

  def unique_suffix = SecureRandom.hex(3)

  def create_customer(name: "Cliente #{unique_suffix}", email: nil, age: 30, **attrs)
    Customer.create!(name:, email: email || "cliente-#{unique_suffix}@example.test", age:, **attrs)
  end

  def create_user(role: "attendant", customer: nil, email: nil, password: PASSWORD)
    customer ||= create_customer if role == "customer"
    User.create!(name: "#{role.capitalize} #{unique_suffix}", email: email || "#{role}-#{unique_suffix}@example.test",
                 password:, role:, customer:)
  end

  def create_plan(name: "Plano #{unique_suffix}", cents: 10_000, starts_on: CATALOG_START)
    plan = SubscriptionPlan.create!(name:, description: "Plano de teste")
    plan.price_versions.create!(amount_cents: cents, starts_on:, source: "seed")
    plan
  end

  def create_service(name: "Serviço #{unique_suffix}", cents: 2_000, category: "addon", starts_on: CATALOG_START)
    service = AdditionalService.create!(name:, category:)
    service.price_versions.create!(amount_cents: cents, starts_on:, source: "seed")
    service
  end

  def create_pack(name: "Pacote #{unique_suffix}", cents: 15_000, services: [], starts_on: CATALOG_START)
    pack = Pack.create!(name:, description: "Pacote de teste")
    pack.price_versions.create!(amount_cents: cents, starts_on:, source: "seed")
    version = pack.pack_versions.create!(version: 1, starts_on:)
    services.each { |s| version.pack_version_services.create!(additional_service: s) }
    pack
  end

  def staff_actor = @staff_actor ||= create_user(role: "attendant")

  def contract!(customer: create_customer, plan: nil, pack: nil, extras: [], on: Date.new(2026, 3, 10), activate: true, discount_code: nil)
    travel_to(on.in_time_zone.change(hour: 10)) do
      Subscriptions::Create.call(customer_id: customer.id, actor: staff_actor, plan_id: plan&.id, pack_id: pack&.id,
                                 extra_ids: extras.map(&:id), activate:, discount_code:, today: on)
    end
  end
end
