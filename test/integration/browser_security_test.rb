require "test_helper"

# Browser-facing protections: the API is same-origin only (no CORS), stores
# user text verbatim and returns it as JSON (escaping is the client's job and
# React does it), and never reflects input into HTML.
class BrowserSecurityTest < ActionDispatch::IntegrationTest
  setup { sign_in(create_user(role: "attendant")) }

  test "cross-origin requests get no CORS grant, and preflights are not answered" do
    api(:get, "/api/v1/plans", headers: { "Origin" => "https://evil.example" })
    assert_response :success
    assert_nil response.headers["Access-Control-Allow-Origin"]
    assert_nil response.headers["Access-Control-Allow-Credentials"]

    process :options, "/api/v1/customers", headers: { "Origin" => "https://evil.example", "Access-Control-Request-Method" => "POST" }
    assert_nil response.headers["Access-Control-Allow-Origin"]
  end

  test "a cross-site form post without the CSRF token is rejected even with a valid session cookie" do
    post "/api/v1/customers", params: { customer: { name: "X", email: "x@example.test", age: 30 } },
                              headers: { "Origin" => "https://evil.example" }
    assert_response :forbidden
    assert_equal "csrf_invalid", json.dig("error", "code")
  end

  test "markup in user input is stored as text and served only as JSON" do
    payload = "<img src=x onerror=alert(1)><script>alert(2)</script>"
    api(:post, "/api/v1/customers", params: { customer: { name: payload.first(120), email: "xss@example.test", age: 30 } })
    assert_response :created
    api(:get, "/api/v1/customers/#{json['id']}")
    assert_equal "application/json", response.media_type
    assert_equal payload.first(120), json["name"]
    assert_equal "nosniff", response.headers["X-Content-Type-Options"]
  end

  test "SQL metacharacters in every search filter are treated as data" do
    probe = "x' OR '1'='1'; DROP TABLE customers; --"
    %w[/api/v1/customers /api/v1/plans /api/v1/packs /api/v1/services /api/v1/subscriptions].each do |path|
      api(:get, path, params: { q: probe })
      assert_response :success, path
      assert_equal 0, json.dig("meta", "total"), path
    end
    assert ActiveRecord::Base.connection.table_exists?(:customers)
  end

  test "malformed JSON is rejected without echoing the body back" do
    post "/api/v1/customers", params: '{"customer": {"name": "segredo-123", ',
                              headers: { "Content-Type" => "application/json", "X-CSRF-Token" => @csrf_token }
    assert_response :bad_request
    assert_equal [ "bad_request", "Malformed request." ], json["error"].values_at("code", "message")
    assert_not_includes response.body, "segredo-123"
  end
end
