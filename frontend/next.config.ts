import type { NextConfig } from "next";

// The browser only talks to this origin. /api/* is proxied at runtime to the
// Rails backend by src/app/api/[...path]/route.ts, so session cookies stay
// first-party and no CORS is needed.

// The Content-Security-Policy is set per request, with a nonce, in src/proxy.ts.
const securityHeaders = [
  { key: "X-Content-Type-Options", value: "nosniff" },
  { key: "X-Frame-Options", value: "DENY" },
  { key: "Referrer-Policy", value: "strict-origin-when-cross-origin" },
  { key: "Permissions-Policy", value: "camera=(), microphone=(), geolocation=()" },
];

const nextConfig: NextConfig = {
  output: "standalone",
  poweredByHeader: false,
  reactStrictMode: true,
  async headers() {
    const noContent = { key: "Content-Security-Policy", value: "default-src 'none'; frame-ancestors 'none'" };
    return [
      { source: "/:path*", headers: securityHeaders },
      // Responses that are never rendered as documents (src/proxy.ts skips them).
      { source: "/api/:path*", headers: [noContent] },
      { source: "/healthz", headers: [noContent] },
    ];
  },
  async redirects() {
    // The original challenge's payment page became demonstration invoices.
    return [{ source: "/pagamento", destination: "/faturas", permanent: false }];
  },
};

export default nextConfig;
