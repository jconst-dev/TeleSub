require "test_helper"

# The database must reject invalid states even when the application layer is
# bypassed. These tests write with raw SQL / update_columns on purpose.
class ConstraintsTest < ActiveSupport::TestCase
  def sql(statement) = ActiveRecord::Base.connection.execute(statement)

  # Each expected failure runs in its own savepoint so the test transaction
  # stays usable for the next assertion.
  def savepoint(&block) = -> { ActiveRecord::Base.transaction(requires_new: true, &block) }

  def assert_db_rejects(&block)
    error = assert_raises(ActiveRecord::StatementInvalid, &savepoint(&block))
    assert_kind_of PG::IntegrityConstraintViolation, error.cause
  end

  def assert_not_unique(&block) = assert_raises(ActiveRecord::RecordNotUnique, &savepoint(&block))

  setup do
    @customer = create_customer
    @plan = create_plan(cents: 10_000)
    @pack = create_pack
  end

  test "subscription requires exactly one of plan or pack" do
    assert_db_rejects { sql("INSERT INTO subscriptions (customer_id, created_at, updated_at) VALUES (#{@customer.id}, now(), now())") }
    assert_db_rejects do
      sql("INSERT INTO subscriptions (customer_id, subscription_plan_id, pack_id, created_at, updated_at) VALUES (#{@customer.id}, #{@plan.id}, #{@pack.id}, now(), now())")
    end
  end

  test "active subscription requires cycle fields; canceled requires canceled_on" do
    sub = contract!(customer: @customer, plan: @plan, activate: false)
    assert_db_rejects { sub.update_columns(status: "active") }
    assert_db_rejects { sub.update_columns(status: "canceled") }
    assert_db_rejects { sub.update_columns(status: "bogus") }
  end

  test "prices: non-negative, bounded, BRL only, no overlapping versions, immutable amounts" do
    assert_db_rejects { PriceVersion.new(item: @plan, amount_cents: -1, starts_on: Date.new(2030, 1, 1)).save!(validate: false) }
    assert_db_rejects { PriceVersion.new(item: @plan, amount_cents: MoneyMath::MAX_CENTS + 1, starts_on: Date.new(2030, 1, 1)).save!(validate: false) }
    assert_db_rejects { PriceVersion.new(item: @plan, amount_cents: 1, currency: "USD", starts_on: Date.new(2030, 1, 1)).save!(validate: false) }
    assert_db_rejects { PriceVersion.new(item: @plan, amount_cents: 1, starts_on: Date.new(2030, 1, 1)).save!(validate: false) } # overlaps the open version
    assert_db_rejects { @plan.price_versions.first.update_columns(amount_cents: 1) }
    assert_db_rejects { PriceVersion.where(id: @plan.price_versions.first.id).delete_all }
  end

  test "catalog names are unique case-insensitively and statuses are constrained" do
    assert_not_unique { sql("INSERT INTO subscription_plans (name, created_at, updated_at) VALUES ('#{@plan.name.upcase}', now(), now())") }
    assert_db_rejects { @plan.update_columns(status: "deleted") }
  end

  test "pack composition cannot repeat a service" do
    service = create_service
    version = @pack.pack_versions.first
    version.pack_version_services.create!(additional_service: service)
    assert_not_unique { version.pack_version_services.create!(additional_service: service) }
  end

  test "a subscription cannot hold the same open extra twice or two open base items" do
    service = create_service
    sub = contract!(customer: @customer, plan: @plan, extras: [ service ])
    extra = sub.items.find(&:extra?)
    assert_not_unique { SubscriptionItem.create!(extra.attributes.except("id", "created_at", "updated_at")) }
    base = sub.items.find(&:base?)
    assert_not_unique { SubscriptionItem.create!(base.attributes.except("id", "created_at", "updated_at")) }
  end

  test "customer email unique case-insensitively and minimum age enforced" do
    assert_not_unique do
      sql("INSERT INTO customers (name, email, age, created_at, updated_at) VALUES ('Outro', '#{@customer.email.upcase}', 30, now(), now())")
    end
    assert_db_rejects { @customer.update_columns(age: 17) }
    assert_db_rejects { @customer.update_columns(age: nil, birth_date: nil) }
  end

  test "issued invoices and their lines are immutable; invoices cannot be deleted" do
    invoice = contract!(customer: @customer, plan: @plan).invoices.first
    assert invoice.open?
    assert_db_rejects { invoice.update_columns(total_cents: 1, subtotal_cents: 1) }
    assert_db_rejects { invoice.items.first.update_columns(amount_cents: 1) }
    assert_db_rejects { invoice.items.create!(kind: "adjustment", description: "x", amount_cents: 1, position: 99) }
    assert_db_rejects { Invoice.where(id: invoice.id).delete_all }
    invoice.update!(status: "void", voided_at: Time.current, void_reason: "teste")
    assert_db_rejects { invoice.update_columns(status: "open", voided_at: nil) }
  end

  test "invoice total must equal its components; one invoice per cycle" do
    invoice = contract!(customer: @customer, plan: @plan).invoices.first
    assert_db_rejects do
      Invoice.create!(invoice.attributes.except("id", "number", "created_at", "updated_at", "paid_at", "voided_at")
                             .merge("number" => "X-1", "status" => "draft", "total_cents" => 1, "period_start" => invoice.period_start + 40, "period_end" => invoice.period_end + 40))
    end
    assert_not_unique do
      Invoice.create!(invoice.attributes.except("id", "number", "created_at", "updated_at", "paid_at", "voided_at").merge("number" => "X-2", "status" => "draft"))
    end
  end

  test "at most one succeeded payment per invoice" do
    invoice = contract!(customer: @customer, plan: @plan).invoices.first
    invoice.payments.create!(status: "succeeded", amount_cents: invoice.total_cents, reference: "SIM-A", processed_at: Time.current)
    assert_not_unique do
      invoice.payments.create!(status: "succeeded", amount_cents: invoice.total_cents, reference: "SIM-B", processed_at: Time.current)
    end
    assert_db_rejects { invoice.payments.create!(status: "failed", amount_cents: 0, reference: "SIM-C", processed_at: Time.current) }
  end

  test "audit events are append-only" do
    event = AuditEvent.record!("test.event", actor: nil)
    assert_db_rejects { sql("UPDATE audit_events SET action = 'x' WHERE id = #{event.id}") }
    assert_db_rejects { sql("DELETE FROM audit_events WHERE id = #{event.id}") }
  end

  test "user role and customer link are consistent; settings are a singleton" do
    assert_db_rejects { sql("INSERT INTO users (name, email, password_digest, role, created_at, updated_at) VALUES ('C', 'c@example.test', 'x', 'customer', now(), now())") }
    assert_db_rejects { sql("INSERT INTO users (name, email, password_digest, role, created_at, updated_at) VALUES ('C', 'c@example.test', 'x', 'root', now(), now())") }
    assert_db_rejects { sql("INSERT INTO app_settings (id, created_at, updated_at) VALUES (2, now(), now())") }
  end

  test "at most one scheduled change per subscription" do
    sub = contract!(customer: @customer, plan: @plan)
    sub.changes_log.create!(action: "schedule_cancel", status: "scheduled", effective_on: Date.new(2026, 4, 10))
    assert_not_unique do
      sub.changes_log.create!(action: "schedule_change", status: "scheduled", effective_on: Date.new(2026, 4, 10))
    end
  end
end
