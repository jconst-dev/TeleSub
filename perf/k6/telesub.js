// TeleSub load test (k6). Synthetic data only: run telesub:demo_seed and
// telesub:load:seed against a database created for the test first.
//
//   k6 run -e BASE_URL=http://web:3000 -e LOAD_PASSWORD=... -e VUS=25 -e MODE=realistic perf/k6/telesub.js
//
// MODE=realistic adds think time (1–3 s) between steps; MODE=saturated does not.
// Staff virtual users mix ~70% reads with writes (customer + contract creation,
// simulated payment); a share of the users act as customers reading their area.
import http from "k6/http";
import { check, sleep } from "k6";
import { Counter } from "k6/metrics";
import exec from "k6/execution";

const BASE = (__ENV.BASE_URL || "http://localhost:3000").replace(/\/$/, "");
const PASSWORD = __ENV.LOAD_PASSWORD;
const MODE = __ENV.MODE || "realistic";
const VUS = Number(__ENV.VUS || 10);
const DURATION = __ENV.DURATION || "2m";
const DOMAIN = "load.example.test";
const unexpected = new Counter("unexpected_responses");

export const options = {
  noCookiesReset: true, // each virtual user keeps its login session across iterations
  scenarios: {
    main: { executor: "constant-vus", vus: VUS, duration: DURATION, gracefulStop: "15s" },
  },
  thresholds: {
    "http_req_duration{kind:read}": ["p(95)<300"],
    "http_req_duration{kind:write}": ["p(95)<500"],
    unexpected_responses: ["count==0"],
  },
  summaryTrendStats: ["avg", "min", "med", "p(90)", "p(95)", "p(99)", "max", "count"],
};

function json(res) {
  try { return res.json(); } catch { return null; }
}

function expectStatus(res, statuses, name) {
  const ok = check(res, { [`${name} status`]: (r) => statuses.includes(r.status) });
  if (!ok) {
    unexpected.add(1, { name, status: String(res.status) });
    if (__ENV.DEBUG) console.warn(`${name}: HTTP ${res.status} ${String(res.body).slice(0, 160)}`);
  }
  return ok;
}

function think() {
  if (MODE === "realistic") sleep(1 + Math.random() * 2);
}

function login(email) {
  const csrf = json(http.get(`${BASE}/api/v1/auth/csrf`, { tags: { name: "csrf", kind: "auth" } }));
  const res = http.post(`${BASE}/api/v1/auth/login`, JSON.stringify({ email, password: PASSWORD }), {
    headers: { "Content-Type": "application/json", "X-CSRF-Token": csrf.csrf_token },
    tags: { name: "login", kind: "auth" },
  });
  expectStatus(res, [200], "login");
  return json(res)?.csrf_token;
}

function api(method, path, body, { token, kind, name, key } = {}) {
  const headers = { Accept: "application/json" };
  if (body !== undefined) headers["Content-Type"] = "application/json";
  if (method !== "GET") headers["X-CSRF-Token"] = token;
  if (key) headers["Idempotency-Key"] = key;
  return http.request(method, `${BASE}/api/v1${path}`, body === undefined ? null : JSON.stringify(body), { headers, tags: { kind, name } });
}

function uuid() {
  return "xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx".replace(/[xy]/g, (c) => {
    const r = (Math.random() * 16) | 0;
    return (c === "x" ? r : (r & 0x3) | 0x8).toString(16);
  });
}

export function setup() {
  if (!PASSWORD) throw new Error("LOAD_PASSWORD is required");
  const token = login(`atendente@${DOMAIN}`);
  const plans = json(api("GET", "/plans?status=active&per_page=100", undefined, { token, kind: "setup", name: "setup" })).data.map((p) => p.id);
  const subs = json(api("GET", "/subscriptions?per_page=100&status=active", undefined, { token, kind: "setup", name: "setup" }));
  return { plans, subscriptionIds: subs.data.map((s) => s.id), totalSubs: subs.meta.total };
}

const state = { token: null, role: null };

function staffIteration(data) {
  const t = state.token;
  const r = (p) => api("GET", p, undefined, { token: t, kind: "read", name: p.split("?")[0].replace(/\/\d+/g, "/:id") });

  expectStatus(r(`/customers?q=cliente-${1 + Math.floor(Math.random() * 1000)}`), [200], "customers search"); think();
  expectStatus(r(`/subscriptions?page=${1 + Math.floor(Math.random() * 20)}`), [200], "subscriptions list"); think();
  const sid = data.subscriptionIds[Math.floor(Math.random() * data.subscriptionIds.length)];
  expectStatus(r(`/subscriptions/${sid}`), [200], "subscription detail"); think();
  expectStatus(r(`/invoices?status=open&page=${1 + Math.floor(Math.random() * 10)}`), [200], "invoices list"); think();

  const planId = data.plans[Math.floor(Math.random() * data.plans.length)];
  const quote = api("POST", "/quote", { plan_id: planId, extra_ids: [] }, { token: t, kind: "read", name: "/quote" });
  expectStatus(quote, [200], "quote"); think();

  if (Math.random() < 0.05) { expectStatus(r("/reports/summary"), [200], "report summary"); think(); }

  if (Math.random() < 0.3) {
    const tag = `${exec.vu.idInTest}-${exec.vu.iterationInScenario}-${Date.now()}`;
    const c = api("POST", "/customers", { customer: { name: `Carga ${tag}`, email: `novo-${tag}@${DOMAIN}`, age: 30 } },
      { token: t, kind: "write", name: "/customers" });
    if (!expectStatus(c, [201], "create customer")) return;
    const key = uuid();
    const body = { customer_id: json(c).id, plan_id: planId, extra_ids: [], activate: true, quote_fingerprint: json(quote)?.fingerprint };
    const sub = api("POST", "/subscriptions", body, { token: t, kind: "write", name: "/subscriptions", key });
    if (!expectStatus(sub, [201, 409], "create subscription")) return;
    // A retried submit with the same key must replay, never duplicate.
    if (Math.random() < 0.2) {
      const again = api("POST", "/subscriptions", body, { token: t, kind: "write", name: "/subscriptions (replay)", key });
      expectStatus(again, [201], "replay subscription");
      check(again, { "replay returns same id": (res) => json(res)?.id === json(sub)?.id });
    }
    think();
    const inv = json(api("GET", `/invoices?subscription_id=${json(sub).id}`, undefined, { token: t, kind: "read", name: "/invoices" }))?.data?.[0];
    if (inv && inv.total.cents > 0) {
      const pay = api("POST", `/invoices/${inv.id}/pay`, { outcome: "succeeded", amount_cents: inv.total.cents },
        { token: t, kind: "write", name: "/invoices/:id/pay", key: uuid() });
      expectStatus(pay, [200, 201], "pay");
    }
    think();
  }
}

function customerIteration() {
  const t = state.token;
  const r = (p, name) => api("GET", p, undefined, { token: t, kind: "read", name });
  expectStatus(r("/auth/session", "/auth/session"), [200], "session"); think();
  expectStatus(r("/subscriptions", "/subscriptions (customer)"), [200], "my subscriptions"); think();
  expectStatus(r("/invoices", "/invoices (customer)"), [200], "my invoices"); think();
  expectStatus(r("/plans?status=active", "/plans"), [200], "plans"); think();
}

export default function (data) {
  if (!state.token) {
    // Every 4th virtual user is a customer (accounts created by telesub:load:seed).
    state.role = exec.vu.idInTest % 4 === 0 ? "customer" : "staff";
    const email = state.role === "staff" ? `atendente@${DOMAIN}` : `cliente-${1 + (exec.vu.idInTest % 100)}@${DOMAIN}`;
    state.token = login(email);
  }
  if (state.role === "staff") staffIteration(data);
  else customerIteration();
}

export function handleSummary(data) {
  const out = __ENV.SUMMARY_FILE;
  const lines = { stdout: textSummary(data) };
  if (out) lines[out] = JSON.stringify(data, null, 2);
  return lines;
}

function textSummary(data) {
  const m = data.metrics;
  const fmt = (k) => {
    const v = m[k]?.values;
    return v ? `p50=${v.med?.toFixed(1)} p95=${v["p(95)"]?.toFixed(1)} p99=${v["p(99)"]?.toFixed(1)} n=${v.count}` : "n/a";
  };
  return [
    `mode=${MODE} vus=${VUS} duration=${DURATION}`,
    `reads  ${fmt("http_req_duration{kind:read}")}`,
    `writes ${fmt("http_req_duration{kind:write}")}`,
    `all    ${fmt("http_req_duration")}  rps=${m.http_reqs?.values.rate?.toFixed(1)}`,
    `failed=${(m.http_req_failed?.values.rate * 100).toFixed(2)}% unexpected=${m.unexpected_responses?.values.count ?? 0}`,
    "",
  ].join("\n");
}
