require "test_helper"

# request.remote_ip keys rate limiting, sign-in throttling, sessions and the
# audit trail, so X-Forwarded-For is honoured only from trusted proxies.
class ClientIpTest < ActionDispatch::IntegrationTest
  setup { @user = create_user(role: "attendant") }

  def login_from(peer, forwarded_for)
    integration_session.remote_addr = peer
    headers = forwarded_for ? { "X-Forwarded-For" => forwarded_for } : {}
    get "/api/v1/auth/csrf", headers:, as: :json
    token = response.parsed_body.fetch("csrf_token")
    post "/api/v1/auth/login", params: { email: @user.email, password: TestData::PASSWORD }, as: :json,
                               headers: headers.merge("X-CSRF-Token" => token)
    assert_response :success
    Session.order(:id).last.ip_address.to_s
  end

  test "an untrusted peer cannot choose its address with X-Forwarded-For" do
    assert_equal "203.0.113.5", login_from("203.0.113.5", "6.6.6.6")
  end

  test "the web container on the private network is trusted to report the client" do
    assert_equal "198.51.100.7", login_from("172.20.0.5", "198.51.100.7")
  end

  test "a spoofed chain behind the trusted proxy resolves to the right-most untrusted address" do
    assert_equal "198.51.100.7", login_from("172.20.0.5", "6.6.6.6, 198.51.100.7")
  end

  test "the trusted proxy list is explicit and excludes public ranges" do
    proxies = Rails.application.config.action_dispatch.trusted_proxies
    assert proxies.any? { |net| net.include?(IPAddr.new("172.20.0.5")) }
    assert proxies.none? { |net| net.include?(IPAddr.new("203.0.113.5")) }
  end
end
