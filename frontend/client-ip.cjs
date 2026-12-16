// Preloaded with `node --require ./client-ip.cjs` before the Next.js server.
//
// Next.js keeps any X-Forwarded-For the client sends and only falls back to
// the socket address when the header is absent, so a browser could choose
// the IP the API rate-limits and audits. This shim replaces the header with a
// single trusted value before Next.js sees the request:
//   TRUSTED_PROXY_HOPS=0 (default): the socket peer address; anything the
//     client sent is ignored.
//   TRUSTED_PROXY_HOPS=N: N reverse proxies you control sit in front of this
//     server; the address appended by the outermost of them is used.
// X-Forwarded-Proto is likewise only trusted from those proxies.
"use strict";
const http = require("node:http");

function clientIp(forwardedFor, peer, hops) {
  const chain = String(forwardedFor || "").split(",").map((s) => s.trim()).filter(Boolean);
  const all = [...chain, peer].filter(Boolean);
  if (all.length === 0) return "";
  return all[Math.max(0, all.length - 1 - hops)];
}

function forwardedProto(header, encrypted, hops) {
  if (hops > 0 && header) return String(header).split(",")[0].trim();
  return encrypted ? "https" : "http";
}

function trustedHops() {
  const n = Number.parseInt(process.env.TRUSTED_PROXY_HOPS || "0", 10);
  return Number.isInteger(n) && n >= 0 && n <= 10 ? n : 0;
}

function install() {
  const hops = trustedHops();
  const emit = http.Server.prototype.emit;
  http.Server.prototype.emit = function (event, req, ...rest) {
    if (event === "request" && req && req.headers && req.socket) {
      req.headers["x-forwarded-for"] = clientIp(req.headers["x-forwarded-for"], req.socket.remoteAddress, hops);
      req.headers["x-forwarded-proto"] = forwardedProto(req.headers["x-forwarded-proto"], req.socket.encrypted, hops);
    }
    return emit.call(this, event, req, ...rest);
  };
}

module.exports = { clientIp, forwardedProto, trustedHops };
if (require.main !== module && !process.env.VITEST) install();
