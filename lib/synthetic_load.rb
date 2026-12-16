# Synthetic, clearly fictitious volume for performance tests. Inserts are set
# based (generate_series) and go through every CHECK, unique index and trigger:
# invoices are created as drafts, receive their lines, then are issued, exactly
# as the billing service does. Never use against a database with real data.
module SyntheticLoad
  SIZES = {
    "small" => { customers: 100, contracts_per_customer: 2, months: 6 },
    "medium" => { customers: 1_000, contracts_per_customer: 2, months: 6 },
    "large" => { customers: 10_000, contracts_per_customer: 2, months: 6 },
    "stress" => { customers: 50_000, contracts_per_customer: 2, months: 6 }
  }.freeze
  EMAIL_DOMAIN = "load.example.test".freeze
  LOAD_USERS = 100

  module_function

  def guard!
    db = ActiveRecord::Base.connection.current_database
    unless db.include?("load") || ENV["SYNTHETIC_LOAD_CONFIRM"] == db
      abort "Refusing to load synthetic data into '#{db}'. Use a database whose name contains 'load', " \
            "or set SYNTHETIC_LOAD_CONFIRM=#{db} to confirm the target."
    end
    abort "Refusing to run in production." if Rails.env.production? && ENV["SYNTHETIC_LOAD_CONFIRM"] != db
  end

  def run(size:, password:, today: Clock.today)
    spec = SIZES.fetch(size) { abort "Unknown size #{size}. Use: #{SIZES.keys.join(', ')}" }
    guard!
    abort "Synthetic data already present; use a fresh database." if Customer.where("email LIKE ?", "%@#{EMAIL_DOMAIN}").exists?

    plans = SubscriptionPlan.active.includes(:price_versions).to_a.filter_map { |p| [ p, p.price_version_on(today) ] if p.price_version_on(today) }
    abort "No active priced plans; run telesub:demo_seed first." if plans.empty?

    conn = ActiveRecord::Base.connection
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    ActiveRecord::Base.transaction do
      # Bulk inserts of the larger sizes outlast the application's statement
      # timeout; lift it for this transaction only.
      conn.execute("SET LOCAL statement_timeout = 0")
      base_id = conn.select_value("SELECT COALESCE(MAX(id), 0) FROM customers").to_i
      insert_customers(conn, spec[:customers], base_id)
      insert_subscriptions(conn, spec, base_id, plans, today)
      insert_invoices(conn, spec, today)
      create_users(password, base_id)
    end
    conn.execute("ANALYZE")
    elapsed = (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).round(1)
    counts = { customers: Customer.count, subscriptions: Subscription.count, invoices: Invoice.count, payments: Payment.count }
    puts "Synthetic #{size} dataset loaded in #{elapsed}s: #{counts}"
    counts
  end

  def insert_customers(conn, count, base_id)
    conn.execute(<<~SQL)
      INSERT INTO customers (name, email, age, status, created_at, updated_at)
      SELECT 'Cliente sintético ' || g, 'cliente-' || g || '@#{EMAIL_DOMAIN}', 18 + (g % 60), 'active', now(), now()
      FROM generate_series(1, #{count.to_i}) AS g
    SQL
  end

  def insert_subscriptions(conn, spec, base_id, plans, today)
    months = spec[:months].to_i
    plan_rows = plans.map.with_index { |(plan, version), i| "(#{i}, #{plan.id}, #{version.id}, #{version.amount_cents}, #{conn.quote(plan.name)})" }.join(", ")
    conn.execute(<<~SQL)
      CREATE TEMP TABLE load_plans (idx int, plan_id bigint, version_id bigint, cents int, name text) ON COMMIT DROP;
      INSERT INTO load_plans VALUES #{plan_rows};
      CREATE TEMP TABLE load_subs ON COMMIT DROP AS
      SELECT c.id AS customer_id, k AS k, p.plan_id, p.version_id, p.cents, p.name,
             (#{conn.quote(today)}::date - make_interval(months => #{months}) - ((c.id * 7 + k) % 27) * interval '1 day')::date AS anchor_on
      FROM customers c
      CROSS JOIN generate_series(1, #{spec[:contracts_per_customer].to_i}) AS k
      JOIN load_plans p ON p.idx = (c.id + k) % (SELECT count(*) FROM load_plans)
      WHERE c.id > #{base_id.to_i};
    SQL
    conn.execute(<<~SQL)
      INSERT INTO subscriptions (customer_id, subscription_plan_id, status, anchor_on, activated_on, current_period_index,
                                 current_period_start, current_period_end, created_at, updated_at)
      SELECT customer_id, plan_id, 'active', anchor_on, anchor_on, #{months},
             (anchor_on + make_interval(months => #{months}))::date, (anchor_on + make_interval(months => #{months + 1}))::date, now(), now()
      FROM load_subs
    SQL
    conn.execute(<<~SQL)
      INSERT INTO subscription_items (subscription_id, kind, subscription_plan_id, price_version_id, description, unit_price_cents,
                                      starts_on, created_at, updated_at)
      SELECT s.id, 'plan', s.subscription_plan_id, ls.version_id, ls.name, ls.cents, s.anchor_on, now(), now()
      FROM subscriptions s JOIN load_subs ls ON ls.customer_id = s.customer_id AND ls.anchor_on = s.anchor_on AND ls.plan_id = s.subscription_plan_id
      WHERE s.customer_id IN (SELECT customer_id FROM load_subs)
    SQL
  end

  # Periods 0..months (the current one included); the last is open, ~5% of the
  # previous ones are left open past due (overdue), the rest are paid.
  def insert_invoices(conn, spec, today)
    months = spec[:months].to_i
    conn.execute(<<~SQL)
      CREATE TEMP TABLE load_inv ON COMMIT DROP AS
      SELECT s.id AS subscription_id, s.customer_id, n AS period_index, i.unit_price_cents AS cents, i.id AS item_id, i.description,
             (s.anchor_on + make_interval(months => n))::date AS period_start,
             (s.anchor_on + make_interval(months => n + 1))::date AS period_end
      FROM subscriptions s
      JOIN subscription_items i ON i.subscription_id = s.id AND i.kind = 'plan'
      CROSS JOIN generate_series(0, #{months}) AS n
      WHERE s.customer_id IN (SELECT customer_id FROM load_subs);

      INSERT INTO invoices (number, kind, customer_id, subscription_id, period_index, period_start, period_end, issued_on, due_on,
                            status, subtotal_cents, total_cents, created_at, updated_at)
      SELECT 'TS-' || extract(year FROM period_start)::int || '-' || lpad(nextval('invoice_number_seq')::text, 6, '0'),
             'recurring', customer_id, subscription_id, period_index, period_start, period_end, period_start, period_start + 5,
             'draft', cents, cents, now(), now()
      FROM load_inv;

      INSERT INTO invoice_items (invoice_id, kind, description, amount_cents, position, subscription_item_id, created_at, updated_at)
      SELECT inv.id, 'recurring', li.description, li.cents, 1, li.item_id, now(), now()
      FROM invoices inv JOIN load_inv li ON li.subscription_id = inv.subscription_id AND li.period_start = inv.period_start
      WHERE inv.status = 'draft';

      UPDATE invoices SET status = 'open', updated_at = now()
      WHERE status = 'draft' AND subscription_id IN (SELECT subscription_id FROM load_inv)
        AND (period_index = #{months} OR (id % 20 = 0 AND due_on < #{conn.quote(today)}::date));

      UPDATE invoices SET status = 'paid', paid_at = (due_on - 1)::timestamp, updated_at = now()
      WHERE status = 'draft' AND subscription_id IN (SELECT subscription_id FROM load_inv);

      INSERT INTO payments (invoice_id, status, amount_cents, reference, processed_at, created_at, updated_at)
      SELECT id, 'succeeded', total_cents, 'SIM-LOAD-' || id, paid_at, paid_at, paid_at
      FROM invoices WHERE status = 'paid' AND subscription_id IN (SELECT subscription_id FROM load_inv);
    SQL
  end

  # One attendant plus customer accounts for the first LOAD_USERS customers.
  def create_users(password, base_id)
    User.create!(name: "Atendente carga", email: "atendente@#{EMAIL_DOMAIN}", role: "attendant", password:)
    Customer.where("id > ?", base_id).order(:id).limit(LOAD_USERS).each do |customer|
      User.create!(name: customer.name, email: customer.email, role: "customer", customer:, password:)
    end
  end
end
