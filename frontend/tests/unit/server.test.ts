// @vitest-environment node
// Server-side pieces: the CSP proxy and the same-origin /api route handler.
import { NextRequest } from "next/server";
import { afterEach, describe, expect, it, vi } from "vitest";
import { buildCsp, proxy } from "@/proxy";
import { GET, POST } from "@/app/api/[...path]/route";

describe("CSP proxy", () => {
  it("issues a fresh nonce per request on both request and response", () => {
    const a = proxy(new NextRequest("http://localhost/painel"));
    const b = proxy(new NextRequest("http://localhost/painel"));
    const csp = a.headers.get("Content-Security-Policy")!;
    const nonce = /'nonce-([^']+)'/.exec(csp)![1]!;
    expect(csp).toBe(buildCsp(nonce, false));
    expect(b.headers.get("Content-Security-Policy")).not.toBe(csp);
    // NextResponse.next() exposes overridden request headers as x-middleware-request-*.
    expect(a.headers.get("x-middleware-request-x-nonce")).toBe(nonce);
    expect(a.headers.get("x-middleware-request-content-security-policy")).toBe(csp);
  });

  it("never allows inline scripts or styles; dev only adds eval", () => {
    const prod = buildCsp("n", false);
    expect(prod).toContain("script-src 'self' 'nonce-n' 'strict-dynamic';");
    expect(prod).toContain("style-src 'self' 'nonce-n';");
    expect(prod).toContain("frame-ancestors 'none'");
    expect(prod).not.toMatch(/(script|style)-src [^;]*'unsafe-inline'/);
    expect(prod).not.toContain("unsafe-eval");
    expect(buildCsp("n", true)).toContain("'strict-dynamic' 'unsafe-eval'");
  });
});

describe("/api route handler", () => {
  afterEach(() => vi.unstubAllEnvs());
  const ctx = (path: string[]) => ({ params: Promise.resolve({ path }) });

  it("forwards only allow-listed headers and the body, and relays cookies", async () => {
    vi.stubEnv("BACKEND_URL", "http://api:5000/");
    const upstream = vi.fn<(url: string, init: RequestInit) => Promise<Response>>(async () => {
      const headers = new Headers({ "content-type": "application/json", "x-request-id": "r1", "x-powered-by": "Rails" });
      headers.append("set-cookie", "a=1; HttpOnly");
      headers.append("set-cookie", "b=2; HttpOnly");
      return new Response('{"ok":true}', { status: 201, headers });
    });
    vi.stubGlobal("fetch", upstream);
    const req = new NextRequest("http://web/api/v1/subscriptions?x=1", {
      method: "POST", body: '{"a":1}',
      headers: { "content-type": "application/json", cookie: "s=1", "x-csrf-token": "t", "idempotency-key": "k", authorization: "Bearer leak", host: "web" },
    });
    const res = await POST(req, ctx(["v1", "subscriptions"]));
    const [url, init] = upstream.mock.calls[0]!;
    expect(url).toBe("http://api:5000/api/v1/subscriptions?x=1");
    const sent = init.headers as Headers;
    expect(sent.get("cookie")).toBe("s=1");
    expect(sent.get("idempotency-key")).toBe("k");
    expect(sent.get("authorization")).toBeNull();
    expect(sent.get("x-forwarded-host")).toBe("web");
    expect(new TextDecoder().decode(init.body as ArrayBuffer)).toBe('{"a":1}');
    expect(init.redirect).toBe("manual");
    expect(res.status).toBe(201);
    expect(res.headers.get("x-request-id")).toBe("r1");
    expect(res.headers.get("x-powered-by")).toBeNull();
    expect(res.headers.getSetCookie()).toEqual(["a=1; HttpOnly", "b=2; HttpOnly"]);
  });

  it("encodes path segments so they cannot escape /api", async () => {
    const upstream = vi.fn<(url: string, init: RequestInit) => Promise<Response>>(async () => new Response(null, { status: 204 }));
    vi.stubGlobal("fetch", upstream);
    await GET(new NextRequest("http://web/api/x"), ctx(["v1", "..%2F", "a/b"]));
    expect(upstream.mock.calls[0]![0]).toBe("http://localhost:5000/api/v1/..%252F/a%2Fb");
    expect(upstream.mock.calls[0]![1].body).toBeUndefined();
  });

  it("answers 502 with the API error shape when the backend is down", async () => {
    vi.stubGlobal("fetch", vi.fn(async () => { throw new TypeError("fetch failed"); }));
    const res = await GET(new NextRequest("http://web/api/v1/health"), ctx(["v1", "health"]));
    expect(res.status).toBe(502);
    expect((await res.json()).error.code).toBe("backend_unavailable");
  });
});
