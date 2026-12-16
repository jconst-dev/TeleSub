// Hand-written view of the JSON contracts in docs/openapi.yaml (the generated
// api-schema.d.ts is checked in CI to keep the spec and the client in step).

export type Money = { cents: number; currency: "BRL" };
export type Role = "admin" | "attendant" | "customer";
export type Page<T> = { data: T[]; meta: { page: number; per_page: number; total: number; total_pages: number } };

export type User = {
  id: number; name: string; email: string; role: Role; status: "active" | "disabled";
  customer_id: number | null; last_login_at: string | null;
};

export type Customer = {
  id: number; name: string; email: string; age: number | null; legacy_age: boolean; birth_date: string | null;
  status: "active" | "inactive"; has_account: boolean; lock_version: number; created_at: string;
  subscriptions?: SubscriptionSummary[]; invoices?: Invoice[];
};

export type CatalogKind = "plans" | "packs" | "services";
export type PriceVersion = { id: number; amount: Money; starts_on: string; ends_on: string | null; source: string };
export type CatalogItem = {
  id: number; type: "plan" | "pack" | "service"; name: string; description: string | null; status: "active" | "archived";
  price: Money | null; lock_version: number; category?: "channel" | "addon";
  services?: { id: number; name: string }[]; composition_version?: number | null;
  price_versions?: PriceVersion[];
  compositions?: { version: number; starts_on: string; ends_on: string | null; services: { id: number; name: string }[] }[];
};

export type Discount = {
  id: number; code: string; name: string; kind: "percent" | "fixed"; percent_bp: number | null; amount: Money | null;
  scope_type: string | null; scope_id: number | null; starts_on: string; ends_on: string | null; status: string;
};

export type Quote = {
  lines: { kind: string; description: string; amount: Money }[];
  subtotal: Money; discount: Money; total: Money;
  redundant_extras: { id: number; name: string }[]; duplicate_extra_ids: number[];
  fingerprint: string; valid_until: string; notice: string;
};

export type SubscriptionItem = {
  id: number; kind: "plan" | "pack" | "extra"; description: string; unit_price: Money; catalog_id: number | null;
  included_services: string[] | null; starts_on: string; ends_on: string | null; price_source: string;
};

export type SubscriptionChange = {
  id: number; action: string; status: string; effective_on: string; reason: string | null;
  payload: Record<string, unknown>; actor: string | null; actor_id: number | null; created_at: string;
};

export type SubscriptionSummary = {
  id: number; customer_id: number; customer_name: string; status: "pending" | "active" | "suspended" | "canceled";
  base: { kind: string; name: string } | null; recurring: Money; current_period_end: string | null;
  activated_on: string | null; canceled_on: string | null; legacy_migrated: boolean;
};

export type Subscription = SubscriptionSummary & {
  anchor_on: string | null; current_period_start: string | null; suspended_on: string | null;
  suspension_reason: string | null; cancellation_reason: string | null; discount: Discount | null;
  items: SubscriptionItem[]; past_items: SubscriptionItem[]; scheduled_change: SubscriptionChange | null;
  history: SubscriptionChange[];
  unbilled_adjustments: { id: number; kind: string; description: string; amount: Money; effective_on: string }[];
  legacy_total: Money | null;
};

export type Payment = {
  id: number; invoice_id: number; status: "pending" | "succeeded" | "failed"; amount: Money; reference: string;
  failure_reason: string | null; processed_at: string | null; created_at: string; simulated: true;
};

export type Invoice = {
  id: number; number: string; kind: string; customer_id: number; subscription_id: number;
  period_start: string; period_end: string; issued_on: string; due_on: string;
  status: "draft" | "open" | "paid" | "void"; display_status: string; overdue: boolean;
  subtotal: Money; discount: Money; adjustments: Money; total: Money;
  paid_at: string | null; voided_at: string | null; void_reason: string | null; demonstration: true;
  customer?: { id: number; name: string; email: string };
  items?: { kind: string; description: string; amount: Money }[];
  payments?: Payment[];
};

export type Notification = {
  id: number; kind: string; title: string; body: string; data: Record<string, unknown>; read_at: string | null; created_at: string;
};

export type AuditEvent = {
  id: number; action: string; actor_id: number | null; actor_role: string | null; target_type: string | null;
  target_id: number | null; request_id: string | null; metadata: Record<string, unknown>; created_at: string;
};

export type Settings = {
  invoice_due_days: number; auto_suspend_enabled: boolean; suspension_grace_days: number;
  billing_catch_up_limit: number; updated_at: string;
};

export type Summary = {
  reference_date: string; from: string; to: string; currency: "BRL";
  mrr_cents: number; active_contracts: number; average_ticket_cents: number; received_cents: number;
  churn: { starting_base: number; canceled: number; rate_bp: number };
  delinquency: { overdue_invoices: number; overdue_cents: number };
  invoices_by_status: { status: string; count: number; total_cents: number }[];
  top_products: { kind: string; id: number; name: string; active_contracts: number }[];
  base_evolution: { month_end: string; active_contracts: number }[];
};
