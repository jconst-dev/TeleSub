# Explicit JSON contracts (documented in docs/openapi.yaml). Money is always
# integer cents plus an ISO currency; dates are ISO 8601.
module Serialize
  module_function

  def money(cents) = { cents:, currency: MoneyMath::CURRENCY }

  def user(user)
    { id: user.id, name: user.name, email: user.email, role: user.role, status: user.status,
      customer_id: user.customer_id, last_login_at: user.last_login_at&.iso8601 }
  end

  def customer(customer, detail: false)
    data = { id: customer.id, name: customer.name, email: customer.email, age: customer.age_on,
             legacy_age: customer.birth_date.nil?, birth_date: customer.birth_date&.iso8601, status: customer.status,
             has_account: customer.user.present?, lock_version: customer.lock_version, created_at: customer.created_at.iso8601 }
    return data unless detail

    data.merge(
      subscriptions: customer.subscriptions.order(id: :desc).limit(50).map { |s| subscription_summary(s) },
      invoices: customer.invoices.order(id: :desc).limit(50).map { |i| invoice(i) }
    )
  end

  def price_version(version)
    { id: version.id, amount: money(version.amount_cents), starts_on: version.starts_on.iso8601,
      ends_on: version.ends_on&.iso8601, source: version.source }
  end

  def catalog_item(item, detail: false, on: Clock.today)
    current = item.price_version_on(on)
    data = { id: item.id, type: catalog_type(item), name: item.name, description: item.description, status: item.status,
             price: current && money(current.amount_cents), lock_version: item.lock_version }
    data[:category] = item.category if item.is_a?(AdditionalService)
    if item.is_a?(Pack)
      version = item.pack_version_on(on)
      data[:services] = version ? version.additional_services.map { |s| { id: s.id, name: s.name } } : []
      data[:composition_version] = version&.version
    end
    return data unless detail

    data[:price_versions] = item.price_versions.map { |v| price_version(v) }
    if item.is_a?(Pack)
      data[:compositions] = item.pack_versions.includes(:additional_services).map do |v|
        { version: v.version, starts_on: v.starts_on.iso8601, ends_on: v.ends_on&.iso8601,
          services: v.additional_services.map { |s| { id: s.id, name: s.name } } }
      end
    end
    data
  end

  def catalog_type(item) = { SubscriptionPlan => "plan", Pack => "pack", AdditionalService => "service" }.fetch(item.class)

  def discount(discount)
    { id: discount.id, code: discount.code, name: discount.name, kind: discount.kind, percent_bp: discount.percent_bp,
      amount: discount.amount_cents && money(discount.amount_cents), scope_type: discount.scope_type, scope_id: discount.scope_id,
      starts_on: discount.starts_on.iso8601, ends_on: discount.ends_on&.iso8601, status: discount.status }
  end

  def quote(result)
    b = result.breakdown
    { lines: b.lines.map { |l| { kind: l.kind, description: l.description, amount: money(l.amount_cents) } },
      subtotal: money(b.subtotal_cents), discount: money(b.discount_cents), total: money(b.total_cents),
      redundant_extras: result.selection.redundant_extras,
      duplicate_extra_ids: result.selection.duplicate_extra_ids,
      fingerprint: result.fingerprint, valid_until: result.valid_until.iso8601,
      notice: "Valores recorrentes mensais. Ajustes proporcionais, quando houver, entram na fatura seguinte." }
  end

  def subscription_item(item)
    { id: item.id, kind: item.kind, description: item.description, unit_price: money(item.unit_price_cents),
      catalog_id: item.catalog_ref.last, included_services: item.included_services,
      starts_on: item.starts_on.iso8601, ends_on: item.ends_on&.iso8601, price_source: item.price_source }
  end

  def subscription_summary(sub)
    { id: sub.id, customer_id: sub.customer_id, customer_name: sub.customer.name, status: sub.status,
      base: sub.base_item && { kind: sub.base_item.kind, name: sub.base_item.description },
      recurring: money(sub.recurring_cents), current_period_end: sub.current_period_end&.iso8601,
      activated_on: sub.activated_on&.iso8601, canceled_on: sub.canceled_on&.iso8601, legacy_migrated: sub.legacy_migrated }
  end

  def subscription(sub)
    subscription_summary(sub).merge(
      anchor_on: sub.anchor_on&.iso8601, current_period_start: sub.current_period_start&.iso8601,
      suspended_on: sub.suspended_on&.iso8601, suspension_reason: sub.suspension_reason,
      cancellation_reason: sub.cancellation_reason,
      discount: sub.discount && discount(sub.discount),
      items: sub.open_items.map { |i| subscription_item(i) },
      past_items: sub.items.reject(&:open?).map { |i| subscription_item(i) },
      scheduled_change: sub.scheduled_change && change(sub.scheduled_change),
      history: sub.changes_log.reverse.map { |c| change(c) },
      unbilled_adjustments: sub.adjustments.select { |a| a.invoice_id.nil? }.map { |a| adjustment(a) },
      legacy_total: sub.legacy_total_cents && money(sub.legacy_total_cents)
    )
  end

  def change(change)
    { id: change.id, action: change.action, status: change.status, effective_on: change.effective_on.iso8601,
      reason: change.reason, payload: change.payload, actor: change.actor&.name, actor_id: change.actor_id, created_at: change.created_at.iso8601 }
  end

  def adjustment(adj)
    { id: adj.id, kind: adj.kind, description: adj.description, amount: money(adj.amount_cents), effective_on: adj.effective_on.iso8601 }
  end

  def invoice(inv, detail: false)
    data = { id: inv.id, number: inv.number, kind: inv.kind, customer_id: inv.customer_id, subscription_id: inv.subscription_id,
             period_start: inv.period_start.iso8601, period_end: inv.period_end.iso8601, issued_on: inv.issued_on.iso8601,
             due_on: inv.due_on.iso8601, status: inv.status, display_status: inv.display_status, overdue: inv.overdue?,
             subtotal: money(inv.subtotal_cents), discount: money(inv.discount_cents), adjustments: money(inv.adjustments_cents),
             total: money(inv.total_cents), paid_at: inv.paid_at&.iso8601, voided_at: inv.voided_at&.iso8601,
             void_reason: inv.void_reason, demonstration: true }
    return data unless detail

    data.merge(
      customer: { id: inv.customer.id, name: inv.customer.name, email: inv.customer.email },
      items: inv.items.map { |i| { kind: i.kind, description: i.description, amount: money(i.amount_cents) } },
      payments: inv.payments.map { |p| payment(p) }
    )
  end

  def payment(payment)
    { id: payment.id, invoice_id: payment.invoice_id, status: payment.status, amount: money(payment.amount_cents),
      reference: payment.reference, failure_reason: payment.failure_reason, processed_at: payment.processed_at&.iso8601,
      created_at: payment.created_at.iso8601, simulated: true }
  end

  def notification(n)
    { id: n.id, kind: n.kind, title: n.title, body: n.body, data: n.data, read_at: n.read_at&.iso8601, created_at: n.created_at.iso8601 }
  end

  def audit_event(e)
    { id: e.id, action: e.action, actor_id: e.actor_id, actor_role: e.actor_role, target_type: e.target_type,
      target_id: e.target_id, request_id: e.request_id, metadata: e.metadata, created_at: e.created_at.iso8601 }
  end

  def settings(s)
    { invoice_due_days: s.invoice_due_days, auto_suspend_enabled: s.auto_suspend_enabled,
      suspension_grace_days: s.suspension_grace_days, billing_catch_up_limit: s.billing_catch_up_limit,
      updated_at: s.updated_at.iso8601 }
  end
end
