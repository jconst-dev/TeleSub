# Builds a small, clearly fictitious dataset for demonstrations and E2E tests.
module DemoSeed
  module_function

  START = Date.new(2026, 1, 1)

  def run(password: nil)
    password ||= SecureRandom.base58(16)
    AppSetting.instance
    ActiveRecord::Base.transaction do
      services = {
        filmes: service("Filmes Premium (demo)", 2_490, "channel"),
        esportes: service("Esportes Ao Vivo (demo)", 3_490, "channel"),
        infantil: service("Infantil (demo)", 1_290, "channel"),
        noticias: service("Notícias 24h (demo)", 990, "channel"),
        hd: service("Pacote HD (demo)", 1_500, "addon"),
        tela: service("Tela extra (demo)", 1_990, "addon")
      }
      plans = {
        essencial: plan("Essencial (demo)", 4_990, "Canais abertos e notícias"),
        mais: plan("Mais (demo)", 7_990, "Essencial + variedades"),
        total: plan("Total (demo)", 12_990, "Grade completa")
      }
      packs = {
        familia: pack("Família (demo)", 9_990, "Infantil, filmes e notícias", [ services[:infantil], services[:filmes], services[:noticias] ]),
        esporte: pack("Esporte Total (demo)", 11_990, "Esportes e HD", [ services[:esportes], services[:hd] ])
      }
      Discount.find_or_create_by!(code: "DEMO10") do |d|
        d.assign_attributes(name: "10% de boas-vindas (demo)", kind: "percent", percent_bp: 1_000, starts_on: START)
      end

      admin = account("admin@telesub.example.test", "Admin Demo", "admin", password)
      attendant = account("atendimento@telesub.example.test", "Atendente Demo", "attendant", password)
      customers = [
        [ "Ana Souza (demo)", "ana.souza@example.test", 34 ],
        [ "Bruno Lima (demo)", "bruno.lima@example.test", 41 ],
        [ "Carla Mendes (demo)", "carla.mendes@example.test", 27 ],
        [ "Diego Rocha (demo)", "diego.rocha@example.test", 52 ],
        [ "Elisa Prado (demo)", "elisa.prado@example.test", 19 ]
      ].map { |name, email, age| Customer.find_or_create_by!(email:) { |c| c.assign_attributes(name:, age:) } }
      account("cliente@telesub.example.test", "Ana Souza (demo)", "customer", password, customer: customers.first)

      contracts(customers, plans, packs, services, attendant) if Subscription.where(customer: customers).none?
      puts "Demo data ready. Accounts: #{admin.email}, #{attendant.email}, cliente@telesub.example.test"
      puts ENV["DEMO_PASSWORD"].present? ? "Password: value of DEMO_PASSWORD" : "Generated password (shown once): #{password}"
    end
  end

  def priced(model, name, cents, attrs)
    record = model.find_or_create_by!(name:) { |r| r.assign_attributes(attrs) }
    record.price_versions.create!(amount_cents: cents, starts_on: START, source: "seed") if record.price_versions.none?
    record
  end

  def service(name, cents, category) = priced(AdditionalService, name, cents, { category: })
  def plan(name, cents, description) = priced(SubscriptionPlan, name, cents, { description: })

  def pack(name, cents, description, services)
    record = priced(Pack, name, cents, { description: })
    if record.pack_versions.none?
      version = record.pack_versions.create!(version: 1, starts_on: START)
      services.each { |s| version.pack_version_services.create!(additional_service: s) }
    end
    record
  end

  def account(email, name, role, password, customer: nil)
    User.find_or_create_by!(email:) { |u| u.assign_attributes(name:, role:, password:, customer:) }
  end

  def contracts(customers, plans, packs, services, actor)
    today = Clock.today
    specs = [
      [ customers[0], { plan_id: plans[:mais].id, extra_ids: [ services[:hd].id ] }, today - 75 ],
      [ customers[1], { pack_id: packs[:esporte].id }, today - 40 ],
      [ customers[2], { plan_id: plans[:essencial].id, discount_code: "DEMO10" }, today - 20 ],
      [ customers[3], { pack_id: packs[:familia].id, extra_ids: [ services[:tela].id ] }, today - 100 ],
      [ customers[4], { plan_id: plans[:total].id }, today - 5 ]
    ]
    specs.each do |customer, selection, start|
      sub = Subscriptions::Create.call(customer_id: customer.id, actor:, today: start, **selection)
      Billing.catch_up!(sub.reload, today:, limit: 12)
    end
    first_invoice = customers[0].invoices.order(:id).first
    Payments::Simulate.call(invoice_id: first_invoice.id, outcome: "succeeded", amount_cents: first_invoice.total_cents, actor:) if first_invoice&.open?
  end
end
