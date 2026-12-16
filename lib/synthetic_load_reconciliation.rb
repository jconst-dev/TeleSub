# Financial invariants checked after load tests: every number here must be
# zero for the run to count. Read-only.
module SyntheticLoadReconciliation
  CHECKS = {
    duplicate_cycle_invoices: <<~SQL,
      SELECT count(*) FROM (SELECT subscription_id, period_start FROM invoices WHERE kind = 'recurring'
                            GROUP BY 1, 2 HAVING count(*) > 1) d
    SQL
    multiple_successful_payments: <<~SQL,
      SELECT count(*) FROM (SELECT invoice_id FROM payments WHERE status = 'succeeded' GROUP BY 1 HAVING count(*) > 1) d
    SQL
    paid_without_successful_payment: <<~SQL,
      SELECT count(*) FROM invoices i WHERE i.status = 'paid' AND i.total_cents > 0
        AND NOT EXISTS (SELECT 1 FROM payments p WHERE p.invoice_id = i.id AND p.status = 'succeeded')
    SQL
    successful_payment_amount_mismatch: <<~SQL,
      SELECT count(*) FROM payments p JOIN invoices i ON i.id = p.invoice_id WHERE p.status = 'succeeded' AND p.amount_cents <> i.total_cents
    SQL
    successful_payment_on_unpaid_invoice: <<~SQL,
      SELECT count(*) FROM payments p JOIN invoices i ON i.id = p.invoice_id WHERE p.status = 'succeeded' AND i.status <> 'paid'
    SQL
    invoice_lines_not_matching_total: <<~SQL,
      SELECT count(*) FROM invoices i WHERE i.status <> 'draft'
        AND i.subtotal_cents <> COALESCE((SELECT sum(amount_cents) FROM invoice_items it WHERE it.invoice_id = i.id AND it.kind = 'recurring'), 0)
    SQL
    active_contracts_without_base_item: <<~SQL
      SELECT count(*) FROM subscriptions s WHERE s.status = 'active'
        AND NOT EXISTS (SELECT 1 FROM subscription_items i WHERE i.subscription_id = s.id AND i.ends_on IS NULL AND i.kind IN ('plan', 'pack'))
    SQL
  }.freeze

  module_function

  def run
    conn = ActiveRecord::Base.connection
    results = CHECKS.transform_values { |sql| conn.select_value(sql).to_i }
    totals = conn.select_one(<<~SQL)
      SELECT (SELECT count(*) FROM invoices) AS invoices,
             (SELECT COALESCE(sum(total_cents), 0) FROM invoices WHERE status = 'paid') AS paid_cents,
             (SELECT COALESCE(sum(amount_cents), 0) FROM payments WHERE status = 'succeeded') AS succeeded_payment_cents
    SQL
    { ok: results.values.all?(&:zero?) && totals["paid_cents"].to_i == totals["succeeded_payment_cents"].to_i,
      checks: results, totals: totals.transform_values(&:to_i) }
  end
end
