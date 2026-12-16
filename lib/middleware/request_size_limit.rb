# Rejects request bodies over the configured size before Rails parses them.
# Chunked bodies carry no Content-Length, so they are read up to the limit
# (plus one byte) and replaced by an in-memory copy when within bounds.
class RequestSizeLimit
  def initialize(app, max_bytes:)
    @app = app
    @max_bytes = max_bytes
  end

  def call(env)
    return too_large if env["CONTENT_LENGTH"].to_i > @max_bytes

    if env["CONTENT_LENGTH"].nil? && env["HTTP_TRANSFER_ENCODING"].to_s.downcase.include?("chunked") && env["rack.input"]
      data = env["rack.input"].read(@max_bytes + 1).to_s
      return too_large if data.bytesize > @max_bytes

      env["rack.input"] = StringIO.new(data)
      env["CONTENT_LENGTH"] = data.bytesize.to_s
    end

    @app.call(env)
  end

  private

  def too_large
    body = { error: { code: "payload_too_large", message: "Request body too large.", details: { max_bytes: @max_bytes } } }.to_json
    [ 413, { "content-type" => "application/json" }, [ body ] ]
  end
end
