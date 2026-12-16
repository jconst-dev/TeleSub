// Same-origin proxy to the Rails API. Implemented as a route handler (not a
// next.config rewrite) so BACKEND_URL is read at runtime: rewrites are frozen
// into the build output, which would pin the image to one backend address.
import type { NextRequest } from "next/server";

export const dynamic = "force-dynamic";

const FORWARD_REQUEST = ["accept", "content-type", "cookie", "x-csrf-token", "idempotency-key", "user-agent", "x-request-id", "x-forwarded-for", "x-forwarded-proto"];
const FORWARD_RESPONSE = ["content-type", "content-disposition", "cache-control", "x-request-id", "retry-after"];
const TIMEOUT_MS = 30_000;

function backendUrl(): string {
  return (process.env.BACKEND_URL ?? "http://localhost:5000").replace(/\/+$/, "");
}

async function proxy(req: NextRequest, { params }: { params: Promise<{ path: string[] }> }) {
  const { path } = await params;
  const target = `${backendUrl()}/api/${path.map(encodeURIComponent).join("/")}${req.nextUrl.search}`;

  const headers = new Headers();
  for (const name of FORWARD_REQUEST) {
    const value = req.headers.get(name);
    if (value) headers.set(name, value);
  }
  headers.set("x-forwarded-host", req.headers.get("host") ?? "");

  let upstream: Response;
  try {
    upstream = await fetch(target, {
      method: req.method,
      headers,
      body: req.method === "GET" || req.method === "HEAD" ? undefined : await req.arrayBuffer(),
      redirect: "manual",
      cache: "no-store",
      signal: AbortSignal.timeout(TIMEOUT_MS),
    });
  } catch {
    return Response.json(
      { error: { code: "backend_unavailable", message: "Serviço indisponível. Tente novamente em instantes.", details: {} } },
      { status: 502 },
    );
  }

  const out = new Headers();
  for (const name of FORWARD_RESPONSE) {
    const value = upstream.headers.get(name);
    if (value) out.set(name, value);
  }
  for (const cookie of upstream.headers.getSetCookie()) out.append("set-cookie", cookie);
  return new Response(upstream.body, { status: upstream.status, headers: out });
}

export { proxy as GET, proxy as POST, proxy as PUT, proxy as PATCH, proxy as DELETE };
