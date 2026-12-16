# The API only returns JSON, PDF and CSV, so its responses forbid any active
# content. The Next.js frontend sets its own CSP for HTML pages.
Rails.application.config.action_dispatch.default_headers = {
  "X-Content-Type-Options" => "nosniff",
  "X-Frame-Options" => "DENY",
  "Referrer-Policy" => "strict-origin-when-cross-origin",
  "Content-Security-Policy" => "default-src 'none'; frame-ancestors 'none'",
  "Permissions-Policy" => "camera=(), microphone=(), geolocation=()"
}
