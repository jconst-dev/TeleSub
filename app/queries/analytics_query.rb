# Aggregate indicators computed in SQL from persisted contracts, invoices and
# payments. Formulas (see docs/domain.md#indicators):
#   MRR            sum of recurring item prices in effect on the date for
#                  contracts in service on that date, net of the contract's
#                  discount; excludes one-off adjustments and payments.
#   Active base    contracts activated on/before the date, not canceled by it,
#                  and not currently suspended since on/before it.
#   Average ticket MRR / active base (0 when the base is empty).
#   Received       sum of succeeded simulated payments processed in the period.
#   Churn          contracts canceled in [from, to] among those active at
#                  `from`, divided by that starting base.
#   Delinquency    open invoices with due date before the reference date.
class AnalyticsQuery
  MAX_RANGE_DAYS = 366
  MAX_MONTHS = 24

  def initialize(conn = ActiveRecord::Base.connection) = @conn = conn

  def summary(from:, to:, on: to)
    validate_range!(from, to)
    mrr = mrr(on:)
    {
      reference_date: on.iso8601, from: from.iso8601, to: to.iso8601, currency: MoneyMath::CURRENCY,
      mrr_cents: mrr[:mrr_cents], active_contracts: mrr[:active],
      average_ticket_cents: mrr[:active].zero? ? 0 : MoneyMath.round_half_up(Rational(mrr[:mrr_cents], mrr[:active])),
      received_cents: received_cents(from:, to:),
      churn: churn(from:, to:),
      delinquency: delinquency(on:),
      invoices_by_status: invoices_by_status(on:),
      top_products: top_products(on:),
      base_evolution: base_evolution(to:, months: 6)
    }
  end

  def mrr(on:)
    row = @conn.select_one(sanitize([ <<~SQL, { d: on } ]))
      WITH active_subs AS (
        SELECT s.id, s.discount_id FROM subscriptions s
        WHERE s.status <> 'pending' AND s.activated_on <= :d
          AND (s.canceled_on IS NULL OR s.canceled_on > :d)
          AND NOT (s.status = 'suspended' AND s.suspended_on <= :d)
      ),
      per_sub AS (
        SELECT a.id,
               COALESCE(sum(si.unit_price_cents), 0) AS gross,
               COALESCE(sum(si.unit_price_cents) FILTER (WHERE d.id IS NOT NULL AND d.status = 'active'
                 AND d.starts_on <= :d AND (d.ends_on IS NULL OR d.ends_on > :d)
                 AND (d.scope_type = 'all'
                   OR (d.scope_type = 'SubscriptionPlan' AND si.subscription_plan_id = d.scope_id)
                   OR (d.scope_type = 'Pack' AND si.pack_id = d.scope_id)
                   OR (d.scope_type = 'AdditionalService' AND si.additional_service_id = d.scope_id))), 0) AS eligible,
               max(d.kind) AS kind, max(d.percent_bp) AS percent_bp, max(d.amount_cents) AS fixed_cents
        FROM active_subs a
        LEFT JOIN subscription_items si ON si.subscription_id = a.id AND si.starts_on <= :d AND (si.ends_on IS NULL OR si.ends_on > :d)
        LEFT JOIN discounts d ON d.id = a.discount_id
        GROUP BY a.id
      )
      SELECT count(*) AS active,
             COALESCE(sum(gross - CASE WHEN eligible = 0 THEN 0
                                       WHEN kind = 'percent' THEN LEAST(eligible, round(eligible::numeric * percent_bp / 10000))
                                       ELSE LEAST(eligible, fixed_cents) END), 0)::bigint AS mrr_cents
      FROM per_sub
    SQL
    { active: row["active"].to_i, mrr_cents: row["mrr_cents"].to_i }
  end

  def received_cents(from:, to:)
    @conn.select_value(sanitize([ <<~SQL, { from: start_of(from), to: start_of(to + 1) } ])).to_i
      SELECT COALESCE(sum(amount_cents), 0) FROM payments
      WHERE status = 'succeeded' AND processed_at >= :from AND processed_at < :to
    SQL
  end

  def churn(from:, to:)
    row = @conn.select_one(sanitize([ <<~SQL, { from:, to: } ]))
      SELECT count(*) AS base,
             count(*) FILTER (WHERE canceled_on IS NOT NULL AND canceled_on BETWEEN :from AND :to) AS canceled
      FROM subscriptions
      WHERE status <> 'pending' AND activated_on <= :from AND (canceled_on IS NULL OR canceled_on > :from)
    SQL
    base = row["base"].to_i
    canceled = row["canceled"].to_i
    { starting_base: base, canceled:, rate_bp: base.zero? ? 0 : MoneyMath.round_half_up(Rational(canceled * 10_000, base)) }
  end

  def delinquency(on:)
    row = @conn.select_one(sanitize([ "SELECT count(*) AS n, COALESCE(sum(total_cents), 0) AS cents FROM invoices WHERE status = 'open' AND due_on < :d", { d: on } ]))
    { overdue_invoices: row["n"].to_i, overdue_cents: row["cents"].to_i }
  end

  def invoices_by_status(on:)
    rows = @conn.select_all(sanitize([ <<~SQL, { d: on } ]))
      SELECT CASE WHEN status = 'open' AND due_on < :d THEN 'overdue' ELSE status END AS status,
             count(*) AS n, COALESCE(sum(total_cents), 0) AS cents
      FROM invoices GROUP BY 1 ORDER BY 1
    SQL
    rows.map { |r| { status: r["status"], count: r["n"].to_i, total_cents: r["cents"].to_i } }
  end

  def top_products(on:, limit: 10)
    rows = @conn.select_all(sanitize([ <<~SQL, { d: on, limit: } ]))
      SELECT si.kind, COALESCE(si.subscription_plan_id, si.pack_id) AS product_id, max(si.description) AS name, count(*) AS n
      FROM subscription_items si JOIN subscriptions s ON s.id = si.subscription_id
      WHERE si.kind IN ('plan','pack') AND s.status <> 'pending' AND s.activated_on <= :d
        AND (s.canceled_on IS NULL OR s.canceled_on > :d)
        AND si.starts_on <= :d AND (si.ends_on IS NULL OR si.ends_on > :d)
      GROUP BY 1, 2 ORDER BY n DESC, name LIMIT :limit
    SQL
    rows.map { |r| { kind: r["kind"], id: r["product_id"].to_i, name: r["name"], active_contracts: r["n"].to_i } }
  end

  def base_evolution(to:, months:)
    months = months.clamp(1, MAX_MONTHS)
    rows = @conn.select_all(sanitize([ <<~SQL, { to:, months: months - 1 } ]))
      SELECT e.month_end,
             (SELECT count(*) FROM subscriptions s WHERE s.status <> 'pending' AND s.activated_on <= e.month_end
                AND (s.canceled_on IS NULL OR s.canceled_on > e.month_end)) AS active
      FROM generate_series(date_trunc('month', :to::date) - make_interval(months => :months),
                           date_trunc('month', :to::date), interval '1 month') AS m,
           LATERAL (SELECT (m + interval '1 month' - interval '1 day')::date AS month_end) e
      ORDER BY e.month_end
    SQL
    rows.map { |r| { month_end: [ Date.parse(r["month_end"].to_s), to ].min.iso8601, active_contracts: r["active"].to_i } }
  end

  private

  def validate_range!(from, to)
    raise DomainError.invalid("`from` must be on or before `to`.", code: "invalid_range") if from > to
    raise DomainError.invalid("Range is limited to #{MAX_RANGE_DAYS} days.", code: "invalid_range") if (to - from).to_i > MAX_RANGE_DAYS
  end

  def start_of(date) = date.in_time_zone(Time.zone).utc

  def sanitize(args) = ActiveRecord::Base.sanitize_sql_array(args)
end
