import { beforeEach, describe, expect, it, vi } from "vitest";
import { api, ApiError, buildUrl, newIdempotencyKey, setCsrfToken } from "@/lib/api";

type FetchMock = ReturnType<typeof vi.fn>;
const call = (m: FetchMock, i: number) => m.mock.calls[i] as [string, RequestInit & { headers: Record<string, string>; body: string }];
const fail = (e: unknown) => e as ApiError;

function json(status: number, body: unknown) {
  return new Response(body === undefined ? null : JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });
}

describe("api client", () => {
  beforeEach(() => setCsrfToken(null));

  it("builds same-origin URLs and drops empty query values", () => {
    expect(buildUrl("/customers", { q: "ana", status: "", page: 2, x: undefined })).toBe("/api/v1/customers?q=ana&page=2");
    expect(buildUrl("/plans")).toBe("/api/v1/plans");
  });

  it("fetches a CSRF token before the first mutation and sends idempotency keys", async () => {
    const fetchMock = vi.fn()
      .mockResolvedValueOnce(json(200, { csrf_token: "tok-1" }))
      .mockResolvedValueOnce(json(201, { id: 7 }));
    vi.stubGlobal("fetch", fetchMock);

    const res = await api.post<{ id: number }>("/subscriptions", { customer_id: 1 }, "key-123");
    expect(res.id).toBe(7);
    expect(call(fetchMock, 0)[0]).toBe("/api/v1/auth/csrf");
    const [url, init] = call(fetchMock, 1);
    expect(url).toBe("/api/v1/subscriptions");
    expect(init.headers["X-CSRF-Token"]).toBe("tok-1");
    expect(init.headers["Idempotency-Key"]).toBe("key-123");
    expect(init.credentials).toBe("same-origin");
    expect(JSON.parse(init.body)).toEqual({ customer_id: 1 });
  });

  it("does not send CSRF headers on GET", async () => {
    const fetchMock = vi.fn().mockResolvedValue(json(200, { data: [] }));
    vi.stubGlobal("fetch", fetchMock);
    await api.get("/plans");
    expect(fetchMock).toHaveBeenCalledTimes(1);
    expect(call(fetchMock, 0)[1].headers["X-CSRF-Token"]).toBeUndefined();
  });

  it("refreshes a stale CSRF token once and retries", async () => {
    setCsrfToken("old");
    const fetchMock = vi.fn()
      .mockResolvedValueOnce(json(403, { error: { code: "csrf_invalid", message: "bad" } }))
      .mockResolvedValueOnce(json(200, { csrf_token: "new" }))
      .mockResolvedValueOnce(json(204, undefined));
    vi.stubGlobal("fetch", fetchMock);
    await api.del("/auth/session");
    expect(fetchMock).toHaveBeenCalledTimes(3);
    expect(call(fetchMock, 2)[1].headers["X-CSRF-Token"]).toBe("new");
  });

  it("maps API errors to ApiError with field details and request id", async () => {
    setCsrfToken("t");
    vi.stubGlobal("fetch", vi.fn().mockResolvedValue(json(422, {
      error: { code: "validation_failed", message: "Email inválido", details: { fields: { email: ["inválido"] } }, request_id: "req-1" },
    })));
    const err = await api.post<never>("/customers", {}).catch(fail);
    expect(err).toBeInstanceOf(ApiError);
    if (!err) throw new Error("expected error");
    expect(err.status).toBe(422);
    expect(err.code).toBe("validation_failed");
    expect(err.fieldErrors).toEqual({ email: ["inválido"] });
    expect(err.requestId).toBe("req-1");
  });

  it("reports network failures with a friendly message and broadcasts 401", async () => {
    vi.stubGlobal("fetch", vi.fn().mockRejectedValue(new TypeError("Failed to fetch")));
    const err = await api.get<never>("/plans").catch(fail);
    expect(err?.code).toBe("network_error");

    const listener = vi.fn();
    window.addEventListener("telesub:unauthorized", listener);
    vi.stubGlobal("fetch", vi.fn().mockResolvedValue(json(401, { error: { code: "unauthenticated", message: "x" } })));
    await api.get("/plans").catch(() => {});
    expect(listener).toHaveBeenCalledTimes(1);
    window.removeEventListener("telesub:unauthorized", listener);
  });

  it("shows Portuguese messages for known error codes and keeps localized validation text", async () => {
    setCsrfToken("t");
    vi.stubGlobal("fetch", vi.fn().mockResolvedValue(json(409, { error: { code: "invoice_paid", message: "Invoice is already paid." } })));
    const known = await api.post<never>("/invoices/1/pay", {}).catch(fail);
    expect(known?.message).toBe("A fatura já está paga.");

    vi.stubGlobal("fetch", vi.fn().mockResolvedValue(json(409, { error: { code: "brand_new_code", message: "Server text" } })));
    const unknown = await api.post<never>("/x", {}).catch(fail);
    expect(unknown?.message).toBe("Server text");
  });

  it("generates unique idempotency keys", () => {
    const keys = new Set(Array.from({ length: 50 }, newIdempotencyKey));
    expect(keys.size).toBe(50);
  });
});
