# Rails' remote_ip honours X-Forwarded-For whatever the immediate peer is; it
# only skips trusted proxies from the right. A client that reaches the API
# directly could therefore pick its own address. This middleware drops the
# forwarding headers unless the peer (REMOTE_ADDR) is a trusted proxy, so
# remote_ip falls back to the real peer address.
class UntrustedForwardingHeaders
  HEADERS = %w[HTTP_X_FORWARDED_FOR HTTP_CLIENT_IP HTTP_FORWARDED HTTP_X_FORWARDED_PROTO
               HTTP_X_FORWARDED_HOST HTTP_X_FORWARDED_PORT].freeze

  def initialize(app, trusted_proxies:)
    @app = app
    @trusted = trusted_proxies
  end

  def call(env)
    HEADERS.each { |h| env.delete(h) } unless trusted?(env["REMOTE_ADDR"])
    @app.call(env)
  end

  private

  def trusted?(addr)
    ip = IPAddr.new(addr.to_s)
    @trusted.any? { |net| net.include?(ip) }
  rescue IPAddr::Error
    false
  end
end
