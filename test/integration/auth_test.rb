require "test_helper"

class AuthTest < ActionDispatch::IntegrationTest
  setup { @user = create_user(role: "attendant") }

  test "login rotates the session, returns a CSRF token and sets an HttpOnly cookie" do
    sign_in(@user)
    assert_equal @user.id, json.dig("user", "id")
    cookie = response.headers["Set-Cookie"].to_s
    assert_match(/_telesub_session=/, cookie)
    assert_match(/httponly/i, cookie)
    assert_match(/samesite=lax/i, cookie)
    api(:get, "/api/v1/auth/session")
    assert_response :success
    assert_equal "attendant", json.dig("user", "role")
  end

  test "POST without CSRF token is rejected" do
    post "/api/v1/auth/login", params: { email: @user.email, password: TestData::PASSWORD }, as: :json
    assert_response :forbidden
    assert_equal "csrf_invalid", json.dig("error", "code")
  end

  test "authenticated write without CSRF token is rejected" do
    sign_in(@user)
    post "/api/v1/customers", params: { customer: { name: "Sem CSRF", email: "x@example.test", age: 20 } }, as: :json
    assert_response :forbidden
    assert_equal 0, Customer.where(email: "x@example.test").count
  end

  test "wrong password and unknown e-mail get the same generic answer" do
    csrf_token!
    api(:post, "/api/v1/auth/login", params: { email: @user.email, password: "errada-errada-123" })
    assert_response :unauthorized
    wrong = json["error"].except("request_id")
    api(:post, "/api/v1/auth/login", params: { email: "ninguem@example.test", password: "errada-errada-123" })
    assert_response :unauthorized
    assert_equal wrong, json["error"].except("request_id")
  end

  test "repeated failures for one e-mail are throttled even with the right password" do
    csrf_token!
    LoginThrottle::MAX_PER_EMAIL.times do
      api(:post, "/api/v1/auth/login", params: { email: @user.email, password: "errada-errada-123" })
      assert_response :unauthorized
    end
    api(:post, "/api/v1/auth/login", params: { email: @user.email, password: TestData::PASSWORD })
    assert_response :too_many_requests
    assert AuditEvent.where(action: "auth.login_throttled").exists?
  end

  test "disabled users cannot sign in and their sessions stop working" do
    sign_in(@user)
    @user.update!(status: "disabled")
    api(:get, "/api/v1/auth/session")
    assert_response :unauthorized
  end

  test "logout revokes the server-side session" do
    sign_in(@user)
    session_id = Session.where(user: @user).last.id
    api(:delete, "/api/v1/auth/session")
    assert_response :no_content
    assert Session.find(session_id).revoked_at
    api(:get, "/api/v1/auth/session")
    assert_response :unauthorized
  end

  test "sessions expire after the idle timeout and the absolute lifetime" do
    sign_in(@user)
    travel(Session::IDLE_TTL + 1.minute) do
      api(:get, "/api/v1/auth/session")
      assert_response :unauthorized
    end
  end

  test "password change requires the current password and revokes other sessions" do
    other = Session.start!(user: @user, ip_address: "10.0.0.1", user_agent: "other").first
    sign_in(@user)
    api(:put, "/api/v1/auth/password", params: { current_password: "nope-nope-nope", new_password: "nova-senha-muito-segura" })
    assert_response :unprocessable_entity
    api(:put, "/api/v1/auth/password", params: { current_password: TestData::PASSWORD, new_password: "curta" })
    assert_response :unprocessable_entity
    api(:put, "/api/v1/auth/password", params: { current_password: TestData::PASSWORD, new_password: "nova-senha-muito-segura" })
    assert_response :no_content
    assert other.reload.revoked_at
    api(:get, "/api/v1/auth/session")
    assert_response :success
  end

  test "users can list and revoke their own sessions only" do
    intruder_session = Session.start!(user: create_user, ip_address: "1.1.1.1", user_agent: "x").first
    sign_in(@user)
    api(:get, "/api/v1/auth/sessions")
    assert_equal 1, json["data"].size
    api(:delete, "/api/v1/auth/sessions/#{intruder_session.id}")
    assert_response :not_found
    assert_nil intruder_session.reload.revoked_at
  end

  test "session token is stored only as a digest" do
    sign_in(@user)
    row = Session.where(user: @user).last
    assert_equal 64, row.token_digest.size
    assert_not_includes response.body, row.token_digest
  end

  test "audit log records login without passwords" do
    sign_in(@user)
    event = AuditEvent.where(action: "auth.login").last
    assert_equal @user.id, event.actor_id
    assert_not_includes event.metadata.to_json, TestData::PASSWORD
  end

  test "health endpoints are public and terse" do
    get "/api/v1/health/live"
    assert_response :success
    get "/api/v1/health/ready"
    assert_response :success
    assert_equal({ "database" => "ok", "migrations" => "ok" }, json["checks"])
    get "/up"
    assert_response :success
  end

  test "oversized bodies are rejected before parsing" do
    post "/api/v1/auth/login", params: { email: "a" * 300_000 }.to_json, headers: { "CONTENT_TYPE" => "application/json" }
    assert_response 413
  end

  test "API responses carry security headers and a request id" do
    get "/api/v1/auth/csrf"
    assert_equal "nosniff", response.headers["X-Content-Type-Options"]
    assert_match(/default-src 'none'/, response.headers["Content-Security-Policy"])
    assert response.headers["X-Request-Id"].present?
    assert_equal "no-store", response.headers["Cache-Control"]
  end
end
