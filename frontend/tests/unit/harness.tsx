// Test harness for page and shell components: a routed fetch double that
// answers like the Rails API, plus the real Theme/Auth/Toast providers. Pages
// are rendered exactly as the app renders them; only the network and the
// Next.js router are replaced.
import { ThemeProvider } from "@mui/material/styles";
import { render, type RenderResult } from "@testing-library/react";
import type { ReactElement } from "react";
import { vi } from "vitest";
import { ToastProvider } from "@/components/Feedback";
import { AuthProvider } from "@/lib/auth";
import { setCsrfToken } from "@/lib/api";
import { theme } from "@/theme";
import type { Role, User } from "@/lib/types";

export const nav = {
  push: vi.fn(),
  replace: vi.fn(),
  back: vi.fn(),
  refresh: vi.fn(),
  prefetch: vi.fn(),
  pathname: "/",
  params: {} as Record<string, string>,
  search: new URLSearchParams(),
};

vi.mock("next/navigation", () => ({
  useRouter: () => nav,
  usePathname: () => nav.pathname,
  useParams: () => nav.params,
  useSearchParams: () => nav.search,
}));

export type Call = { method: string; path: string; query: URLSearchParams; body: unknown; headers: Record<string, string> };
type Reply = { status?: number; body?: unknown };
type Handler = unknown | Reply | ((call: Call) => unknown);
export type Routes = Record<string, Handler>;

export const money = (cents: number) => ({ cents, currency: "BRL" as const });

export function userFor(role: Role, extra: Partial<User> = {}): User {
  return {
    id: 1, name: role === "customer" ? "Cliente Teste" : "Equipe Teste", email: `${role}@example.test`, role,
    status: "active", customer_id: role === "customer" ? 7 : null, last_login_at: null, ...extra,
  };
}

export const page = <T,>(data: T[], extra: Partial<{ page: number; total_pages: number }> = {}) => ({
  data, meta: { page: extra.page ?? 1, per_page: 25, total: data.length, total_pages: extra.total_pages ?? 1 },
});

export const apiError = (status: number, code: string, message = code, details: Record<string, unknown> = {}) =>
  ({ status, body: { error: { code, message, details } } });

function isReply(h: unknown): h is Reply {
  return !!h && typeof h === "object" && ("status" in h) && Object.keys(h).every((k) => k === "status" || k === "body");
}

/**
 * Installs a fetch double. Route keys are "METHOD /path" with the /api/v1
 * prefix and query string removed; a key ending in "*" matches by prefix.
 * Unknown routes answer 404 so a missing fixture fails loudly in the test.
 */
export function mockApi(routes: Routes, role: Role | null = "admin", user?: User) {
  const calls: Call[] = [];
  const session = role ? { user: user ?? userFor(role), csrf_token: "csrf-test" } : null;
  const all: Routes = {
    "GET /auth/session": session ?? apiError(401, "unauthenticated"),
    "GET /auth/csrf": { csrf_token: "csrf-test" },
    "DELETE /auth/session": { status: 204 },
    ...routes,
  };
  const fetchMock = vi.fn(async (input: RequestInfo | URL, init: RequestInit = {}) => {
    const url = new URL(String(input), "http://localhost");
    const method = (init.method ?? "GET").toUpperCase();
    const path = url.pathname.replace(/^\/api\/v1/, "");
    const body = typeof init.body === "string" ? JSON.parse(init.body) : undefined;
    const call: Call = { method, path, query: url.searchParams, body, headers: (init.headers ?? {}) as Record<string, string> };
    calls.push(call);
    const key = `${method} ${path}`;
    let handler: Handler | undefined = all[key];
    if (handler === undefined) {
      const prefix = Object.keys(all).find((k) => k.endsWith("*") && key.startsWith(k.slice(0, -1)));
      handler = prefix ? all[prefix] : apiError(404, "not_found", `no fixture for ${key}`);
    }
    const out = typeof handler === "function" ? (handler as (c: Call) => unknown)(call) : handler;
    const reply: Reply = isReply(out) ? out : { status: 200, body: out };
    const status = reply.status ?? 200;
    return new Response(status === 204 ? null : JSON.stringify(reply.body ?? {}), {
      status, headers: { "Content-Type": "application/json" },
    });
  });
  vi.stubGlobal("fetch", fetchMock);
  setCsrfToken(null);
  return {
    calls,
    /** Mutating calls (POST/PUT/DELETE) excluding session housekeeping. */
    writes: () => calls.filter((c) => c.method !== "GET" && !c.path.startsWith("/auth/")),
    gets: (path: string) => calls.filter((c) => c.method === "GET" && c.path === path),
  };
}

export function renderPage(ui: ReactElement, opts: { path?: string; params?: Record<string, string>; search?: string } = {}): RenderResult {
  nav.pathname = opts.path ?? "/";
  nav.params = opts.params ?? {};
  nav.search = new URLSearchParams(opts.search ?? "");
  for (const fn of [nav.push, nav.replace, nav.back, nav.refresh]) fn.mockClear();
  return render(
    <ThemeProvider theme={theme}>
      <AuthProvider>
        <ToastProvider>{ui}</ToastProvider>
      </AuthProvider>
    </ThemeProvider>,
  );
}
