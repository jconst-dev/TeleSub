require "test_helper"

class RequestSizeLimitTest < ActiveSupport::TestCase
  setup do
    @seen = nil
    @app = RequestSizeLimit.new(->(env) { @seen = env["rack.input"].read; [ 200, {}, [ "ok" ] ] }, max_bytes: 10)
  end

  def env_for(body, headers = {})
    Rack::MockRequest.env_for("/api/v1/customers", { method: "POST", input: body }.merge(headers))
  end

  test "rejects a declared length over the limit without calling the app" do
    status, headers, body = @app.call(env_for("x" * 11))
    assert_equal 413, status
    assert_equal "application/json", headers["content-type"]
    assert_equal "payload_too_large", JSON.parse(body.join).dig("error", "code")
    assert_nil @seen
  end

  test "passes bodies within the limit" do
    assert_equal 200, @app.call(env_for("x" * 10)).first
    assert_equal "x" * 10, @seen
  end

  test "bounds chunked bodies that carry no Content-Length" do
    big = env_for("y" * 50).tap { |e| e.delete("CONTENT_LENGTH"); e["HTTP_TRANSFER_ENCODING"] = "chunked" }
    assert_equal 413, @app.call(big).first
    assert_nil @seen

    small = env_for("y" * 5).tap { |e| e.delete("CONTENT_LENGTH"); e["HTTP_TRANSFER_ENCODING"] = "chunked" }
    assert_equal 200, @app.call(small).first
    assert_equal "yyyyy", @seen
  end

  test "is installed in the application middleware stack" do
    assert_includes Rails.application.middleware.map(&:klass), RequestSizeLimit
  end
end
