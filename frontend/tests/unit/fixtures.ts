// Fictitious API payloads shaped like docs/openapi.yaml.
import type { Customer, Invoice, Payment, Subscription, SubscriptionSummary, Summary } from "@/lib/types";
import { money } from "./harness";

export const subscriptionSummary = (extra: Partial<SubscriptionSummary> = {}): SubscriptionSummary => ({
  id: 11, customer_id: 7, customer_name: "Ana Exemplo", status: "active", base: { kind: "plan", name: "Plano Família" },
  recurring: money(12990), current_period_end: "2026-12-31", activated_on: "2026-01-01", canceled_on: null,
  legacy_migrated: false, ...extra,
});

export const invoice = (extra: Partial<Invoice> = {}): Invoice => ({
  id: 21, number: "TS-2026-000021", kind: "recurring", customer_id: 7, subscription_id: 11,
  period_start: "2026-12-01", period_end: "2026-12-31", issued_on: "2026-12-01", due_on: "2026-12-11",
  status: "open", display_status: "open", overdue: false,
  subtotal: money(12990), discount: money(0), adjustments: money(0), total: money(12990),
  paid_at: null, voided_at: null, void_reason: null, demonstration: true,
  customer: { id: 7, name: "Ana Exemplo", email: "ana@example.test" },
  items: [{ kind: "plan", description: "Plano Família", amount: money(12990) }], payments: [], ...extra,
});

export const payment = (extra: Partial<Payment> = {}): Payment => ({
  id: 31, invoice_id: 21, status: "pending", amount: money(12990), reference: "SIM-31", failure_reason: null,
  processed_at: null, created_at: "2026-12-05T10:00:00Z", simulated: true, ...extra,
});

export const customer = (extra: Partial<Customer> = {}): Customer => ({
  id: 7, name: "Ana Exemplo", email: "ana@example.test", age: 34, legacy_age: false, birth_date: "1992-03-10",
  status: "active", has_account: true, lock_version: 0, created_at: "2026-01-01T00:00:00Z",
  subscriptions: [subscriptionSummary()], invoices: [invoice()], ...extra,
});

export const subscription = (extra: Partial<Subscription> = {}): Subscription => ({
  ...subscriptionSummary(),
  anchor_on: "2026-01-01", current_period_start: "2026-12-01", suspended_on: null, suspension_reason: null,
  cancellation_reason: null, discount: null,
  items: [{
    id: 1, kind: "plan", description: "Plano Família", unit_price: money(12990), catalog_id: 2,
    included_services: ["Canal Notícias"], starts_on: "2026-01-01", ends_on: null, price_source: "catalog",
  }],
  past_items: [], scheduled_change: null, history: [], unbilled_adjustments: [], legacy_total: null, ...extra,
});

export const summary = (extra: Partial<Summary> = {}): Summary => ({
  reference_date: "2026-12-16", from: "2026-12-01", to: "2026-12-31", currency: "BRL",
  mrr_cents: 129900, active_contracts: 10, average_ticket_cents: 12990, received_cents: 50000,
  churn: { starting_base: 10, canceled: 1, rate_bp: 1000 },
  delinquency: { overdue_invoices: 2, overdue_cents: 25980 },
  invoices_by_status: [{ status: "paid", count: 4, total_cents: 51960 }],
  top_products: [{ kind: "plan", id: 2, name: "Plano Família", active_contracts: 6 }],
  base_evolution: [{ month_end: "2026-11-30", active_contracts: 9 }, { month_end: "2026-12-31", active_contracts: 10 }],
  ...extra,
});
