require_relative "boot"

require "rails"
require "active_model/railtie"
require "active_job/railtie"
require "active_record/railtie"
require "action_controller/railtie"
require "action_mailer/railtie"
require "rails/test_unit/railtie"

Bundler.require(*Rails.groups)

module TvSubscription
  class Application < Rails::Application
    config.load_defaults 8.1

    config.autoload_lib(ignore: %w[assets tasks middleware])

    # Timestamps are stored in UTC; business dates (billing, due dates) use the
    # commercial time zone. See docs/domain.md.
    config.time_zone = ENV.fetch("APP_TIME_ZONE", "America/Sao_Paulo")
    config.active_record.default_timezone = :utc
    config.active_record.schema_format = :sql
    config.i18n.default_locale = :"pt-BR"
    config.i18n.available_locales = [ :"pt-BR", :en ]

    # JSON API served same-origin behind the Next.js proxy. Cookie sessions are
    # needed for authentication, so the cookie/session middleware stays enabled.
    config.api_only = true
    config.middleware.use ActionDispatch::Cookies
    config.middleware.use ActionDispatch::Session::CookieStore,
      key: "_telesub_session",
      same_site: :lax,
      httponly: true,
      secure: ENV.fetch("SESSION_COOKIE_SECURE", Rails.env.production?.to_s) == "true",
      expire_after: nil

    config.active_job.queue_adapter = :solid_queue

    # Only these peers may set X-Forwarded-For (request.remote_ip drives rate
    # limiting, sign-in throttling, sessions and audit). The API is reached
    # only through the web container on the internal network, which pins the
    # header to the real client (frontend/client-ip.cjs). Default: loopback
    # and private ranges; set TRUSTED_PROXIES (comma-separated CIDRs) to narrow it.
    config.action_dispatch.trusted_proxies =
      ENV.fetch("TRUSTED_PROXIES", "127.0.0.0/8,::1/128,10.0.0.0/8,172.16.0.0/12,192.168.0.0/16,fc00::/7")
         .split(",").map(&:strip).reject(&:empty?).map { |cidr| IPAddr.new(cidr) }
    require_relative "../lib/middleware/untrusted_forwarding_headers"
    config.middleware.insert_before 0, UntrustedForwardingHeaders,
                                    trusted_proxies: config.action_dispatch.trusted_proxies

    require_relative "../lib/middleware/request_size_limit"
    config.middleware.insert_before 0, RequestSizeLimit, max_bytes: ENV.fetch("MAX_REQUEST_BYTES", 256 * 1024).to_i

    config.generators do |g|
      g.test_framework :test_unit, fixture: false
    end
  end
end
