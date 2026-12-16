import { describe, expect, it } from "vitest";
// eslint-disable-next-line @typescript-eslint/no-require-imports
const { clientIp, forwardedProto, trustedHops } = require("../../client-ip.cjs");

describe("client-ip shim", () => {
  it("ignores a client-supplied X-Forwarded-For when no proxy is trusted", () => {
    expect(clientIp("6.6.6.6", "203.0.113.9", 0)).toBe("203.0.113.9");
    expect(clientIp("6.6.6.6, 7.7.7.7", "203.0.113.9", 0)).toBe("203.0.113.9");
    expect(clientIp(undefined, "203.0.113.9", 0)).toBe("203.0.113.9");
  });

  it("takes the address appended by the outermost trusted proxy", () => {
    // client spoofs 6.6.6.6; the reverse proxy (10.0.0.2) appends the real 198.51.100.7
    expect(clientIp("6.6.6.6, 198.51.100.7", "10.0.0.2", 1)).toBe("198.51.100.7");
    // two proxies: CDN appends the client, the load balancer appends the CDN
    expect(clientIp("6.6.6.6, 198.51.100.7, 192.0.2.50", "10.0.0.2", 2)).toBe("198.51.100.7");
  });

  it("never walks past the start of the chain", () => {
    expect(clientIp("", "10.0.0.2", 3)).toBe("10.0.0.2");
    expect(clientIp("", undefined, 0)).toBe("");
  });

  it("trusts X-Forwarded-Proto only from trusted proxies", () => {
    expect(forwardedProto("https", false, 0)).toBe("http");
    expect(forwardedProto("https", true, 0)).toBe("https");
    expect(forwardedProto("https, http", false, 1)).toBe("https");
    expect(forwardedProto(undefined, false, 1)).toBe("http");
  });

  it("accepts only a small non-negative hop count", () => {
    const original = process.env.TRUSTED_PROXY_HOPS;
    for (const [value, expected] of [["1", 1], ["-1", 0], ["abc", 0], ["99", 0], [undefined, 0]] as const) {
      if (value === undefined) delete process.env.TRUSTED_PROXY_HOPS;
      else process.env.TRUSTED_PROXY_HOPS = value;
      expect(trustedHops()).toBe(expected);
    }
    if (original === undefined) delete process.env.TRUSTED_PROXY_HOPS;
    else process.env.TRUSTED_PROXY_HOPS = original;
  });
});
