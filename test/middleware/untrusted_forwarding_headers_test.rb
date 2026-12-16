require "test_helper"

class UntrustedForwardingHeadersTest < ActiveSupport::TestCase
  TRUSTED = [ IPAddr.new("172.16.0.0/12"), IPAddr.new("127.0.0.0/8") ].freeze

  def forwarded_after(remote_addr)
    seen = nil
    app = ->(env) { seen = env.slice("HTTP_X_FORWARDED_FOR", "HTTP_X_FORWARDED_PROTO", "HTTP_CLIENT_IP", "HTTP_FORWARDED"); [ 200, {}, [] ] }
    env = { "REMOTE_ADDR" => remote_addr, "HTTP_X_FORWARDED_FOR" => "6.6.6.6", "HTTP_X_FORWARDED_PROTO" => "https",
            "HTTP_CLIENT_IP" => "6.6.6.6", "HTTP_FORWARDED" => "for=6.6.6.6" }
    UntrustedForwardingHeaders.new(app, trusted_proxies: TRUSTED).call(env)
    seen
  end

  test "keeps forwarding headers from a trusted proxy" do
    assert_equal "6.6.6.6", forwarded_after("172.20.0.5")["HTTP_X_FORWARDED_FOR"]
    assert_equal "https", forwarded_after("172.20.0.5")["HTTP_X_FORWARDED_PROTO"]
  end

  test "drops every forwarding header from an untrusted or malformed peer" do
    [ "203.0.113.5", "not-an-ip", nil ].each do |peer|
      assert_empty forwarded_after(peer), "peer #{peer.inspect}"
    end
  end
end
