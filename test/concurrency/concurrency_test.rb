require "test_helper"

# Real races: committed data, one database connection per thread, threads
# released together by a barrier. Each scenario repeats a few rounds.
class ConcurrencyTest < ActiveSupport::TestCase
  self.use_transactional_tests = false
  ROUNDS = Integer(ENV.fetch("CONCURRENCY_ROUNDS", 3))

  TABLES = %w[payments invoice_items subscription_adjustments invoices subscription_changes subscription_items subscriptions
              notifications idempotency_records audit_events sessions users customers discounts pack_version_services
              pack_versions price_versions packs subscription_plans additional_services].freeze

  teardown do
    ActiveRecord::Base.connection.execute("TRUNCATE #{TABLES.join(', ')} RESTART IDENTITY CASCADE")
  end

  # Runs the block in `n` threads that start at the same time; returns the
  # results (or exceptions) per thread.
  def race(n)
    barrier = Concurrent::CyclicBarrier.new(n)
    threads = Array.new(n) do |i|
      Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do
          barrier.wait(10)
          yield i
        rescue StandardError => e
          e
        end
      end
    end
    threads.map(&:value)
  end

  def fresh_invoice(cents: 4_000)
    contract!(plan: create_plan(cents:), on: Date.new(2026, 3, 10)).invoices.first
  end

  test "simultaneous payments settle an invoice exactly once" do
    actor = create_user
    ROUNDS.times do
      invoice = fresh_invoice
      results = race(5) { Payments::Simulate.call(invoice_id: invoice.id, outcome: "succeeded", amount_cents: 4_000, actor:) }
      successes = results.count { |r| r.is_a?(Payment) }
      errors = results.grep(DomainError).map(&:code).uniq
      assert_equal 1, successes
      assert_empty errors - %w[invoice_paid payment_pending]
      assert_equal 1, Payment.where(invoice_id: invoice.id, status: "succeeded").count
      assert invoice.reload.paid?
    end
  end

  test "payment racing a void: exactly one wins and the invoice is consistent" do
    actor = create_user
    ROUNDS.times do
      invoice = fresh_invoice
      results = race(2) do |i|
        if i.zero?
          Payments::Simulate.call(invoice_id: invoice.id, outcome: "succeeded", amount_cents: 4_000, actor:)
        else
          Invoices::Void.call(invoice_id: invoice.id, actor:, reason: "corrida")
        end
      end
      assert_equal 1, results.count { |r| !r.is_a?(Exception) }, results.inspect
      invoice.reload
      if invoice.paid?
        assert_equal 1, invoice.payments.where(status: "succeeded").count
      else
        assert invoice.void?
        assert_equal 0, invoice.payments.where(status: "succeeded").count
      end
    end
  end

  test "parallel billing workers never duplicate a cycle" do
    subs = Array.new(6) { contract!(plan: create_plan, on: Date.new(2026, 1, 10)) }
    travel_to(Time.zone.local(2026, 4, 10, 10)) do
      results = race(4) { BillingRunJob.perform_now }
      assert(results.none? { |r| r.is_a?(Exception) }, results.inspect)
      assert_equal 6 * 3, results.sum { |r| r[:invoices] }
    end
    subs.each do |sub|
      assert_equal [ 0, 1, 2, 3 ], sub.invoices.order(:period_index).pluck(:period_index)
    end
    assert_equal Invoice.count, Invoice.distinct.count(:number)
  end

  test "billing skips a contract locked elsewhere, then bills it once in the final pass" do
    locked_sub, free_sub = Array.new(2) { contract!(plan: create_plan, on: Date.new(2026, 1, 10)) }
    holding = Concurrent::Event.new
    billed_while_locked = nil
    holder = Thread.new do
      ActiveRecord::Base.connection_pool.with_connection do
        ActiveRecord::Base.transaction do
          Subscription.lock.find(locked_sub.id)
          holding.set
          sleep 1
          # Still holding the lock: the free contract must already be billed.
          billed_while_locked = Invoice.where(subscription_id: free_sub.id).count
        end
      end
    end
    holding.wait(10)
    stats = travel_to(Time.zone.local(2026, 2, 10, 10)) { BillingRunJob.perform_now }
    holder.join

    assert_equal 2, billed_while_locked, "first pass must not queue behind the locked contract"
    assert_empty stats[:failures]
    assert_equal [ 2, 2 ], [ stats[:processed], stats[:invoices] ]
    [ locked_sub, free_sub ].each { |sub| assert_equal [ 0, 1 ], sub.invoices.order(:period_index).pluck(:period_index) }
  end

  test "cancel racing the renewal boundary never bills after cancellation" do
    actor = create_user
    ROUNDS.times do
      sub = contract!(plan: create_plan, on: Date.new(2026, 3, 10))
      travel_to(Time.zone.local(2026, 4, 10, 10)) do
        race(2) do |i|
          if i.zero?
            Subscriptions::Cancel.call(subscription_id: sub.id, actor:, at: "now", reason: "corrida", today: Date.new(2026, 4, 10))
          else
            BillingRunJob.perform_now
          end
        end
      end
      sub.reload
      assert sub.canceled?
      assert(sub.invoices.where(kind: "recurring").all? { |inv| inv.period_start < sub.canceled_on || inv.period_start == sub.canceled_on && inv.issued_on <= sub.canceled_on })
      assert_operator sub.invoices.where(kind: "recurring").where("period_start > ?", sub.canceled_on).count, :==, 0
    end
  end

  test "two immediate changes on one contract are serialized without double adjustments" do
    actor = create_user
    premium = create_plan(cents: 20_000)
    ROUNDS.times do
      sub = contract!(plan: create_plan(cents: 10_000), on: Date.new(2026, 4, 1))
      travel_to(Time.zone.local(2026, 4, 16, 10)) do
        results = race(3) do
          Subscriptions::Change.call(subscription_id: sub.id, actor:, timing: "immediate", plan_id: premium.id, today: Date.new(2026, 4, 16))
        end
        assert_equal 1, results.count { |r| r.is_a?(Subscription) }, results.inspect
        assert_equal %w[no_change], results.grep(DomainError).map(&:code).uniq
      end
      assert_equal 5_000, sub.adjustments.sum(:amount_cents)
      assert_equal 1, sub.items.where(ends_on: nil).count
    end
  end

  test "archiving a plan while contracts are being created never yields a contract after the archive" do
    actor = create_user
    customer = create_customer
    plan = create_plan
    results = race(6) do |i|
      if i.zero?
        Catalog::Admin.set_status!(plan, status: "archived", actor:)
      else
        Subscriptions::Create.call(customer_id: customer.id, actor:, plan_id: plan.id, today: Date.new(2026, 3, 10))
      end
    end
    assert(results.grep(Exception).all? { |e| e.is_a?(DomainError) && e.code == "unavailable_item" }, results.inspect)
    archived_at = plan.reload.archived_at
    SubscriptionItem.where(subscription_plan_id: plan.id).find_each do |item|
      assert_operator item.created_at, :<=, archived_at
    end
  end

  test "concurrent requests with the same Idempotency-Key create one contract" do
    user = create_user
    customer = create_customer
    plan = create_plan
    key = "race-#{SecureRandom.hex(6)}"
    sessions = Array.new(4) do
      s = ActionDispatch::Integration::Session.new(Rails.application)
      s.get "/api/v1/auth/csrf"
      token = JSON.parse(s.response.body)["csrf_token"]
      s.post "/api/v1/auth/login", params: { email: user.email, password: TestData::PASSWORD }.to_json,
                                   headers: { "CONTENT_TYPE" => "application/json", "X-CSRF-Token" => token }
      [ s, JSON.parse(s.response.body)["csrf_token"] ]
    end
    statuses = race(4) do |i|
      s, token = sessions[i]
      s.post "/api/v1/subscriptions", params: { customer_id: customer.id, plan_id: plan.id }.to_json,
                                      headers: { "CONTENT_TYPE" => "application/json", "X-CSRF-Token" => token, "Idempotency-Key" => key }
      s.response.status
    end
    assert_equal 1, Subscription.where(customer:).count, statuses.inspect
    assert(statuses.all? { |st| [ 201, 409 ].include?(st) }, statuses.inspect)
    assert_includes statuses, 201
  end
end
