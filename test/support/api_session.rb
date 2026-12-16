# Integration helpers that behave like the browser client: fetch a CSRF token,
# sign in with the session cookie and send JSON.
module ApiSession
  def csrf_token!
    get "/api/v1/auth/csrf", as: :json
    @csrf_token = response.parsed_body.fetch("csrf_token")
  end

  def sign_in(user, password: TestData::PASSWORD)
    csrf_token!
    post "/api/v1/auth/login", params: { email: user.email, password: }, as: :json, headers: { "X-CSRF-Token" => @csrf_token }
    assert_response :success, -> { response.body }
    @csrf_token = response.parsed_body.fetch("csrf_token")
    user
  end

  def api(method, path, params: nil, idempotency_key: nil, headers: {})
    csrf_token! if @csrf_token.nil? && method != :get
    h = { "X-CSRF-Token" => @csrf_token.to_s }.merge(headers)
    h["Idempotency-Key"] = idempotency_key if idempotency_key
    if method == :get
      get path, params:, headers: h
    else
      send(method, path, params:, headers: h, as: :json)
    end
    response.parsed_body if response.media_type == "application/json" && response.body.present?
  end

  def json = response.parsed_body

  def new_key = "test-#{SecureRandom.hex(8)}"
end
