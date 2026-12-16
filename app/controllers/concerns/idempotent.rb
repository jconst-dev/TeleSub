# Idempotency for financial operations. The Idempotency-Key header is scoped
# by user and operation and bound to a hash of the request payload:
#   same key + same payload  -> the stored response is replayed
#   same key + other payload -> 409 idempotency_key_reused
#   same key still running   -> 409 idempotency_in_progress
# The operation and the stored response commit in the same transaction, so a
# replay never returns a response for work that was rolled back. Failed
# attempts release the key so the client can retry. Records expire after 24 h.
module Idempotent
  KEY_FORMAT = /\A[A-Za-z0-9_:\-]{8,128}\z/
  STALE_PROCESSING = 5.minutes

  private

  def idempotent(operation)
    key = request.headers["Idempotency-Key"].to_s
    unless key.match?(KEY_FORMAT)
      raise DomainError.new("Idempotency-Key header (8-128 chars of [A-Za-z0-9_:-]) is required.",
                            code: "idempotency_key_required", status: :bad_request)
    end

    digest = OpenSSL::Digest::SHA256.hexdigest([ operation, canonical_params ].to_json)
    record = claim_key(operation, key, digest)
    return if performed?

    begin
      status, body = Transactional.run do
        result = yield
        record.update!(state: "completed", response_status: Rack::Utils.status_code(result.first), response_body: result.last)
        result
      end
      render json: body, status:
    rescue StandardError
      IdempotencyRecord.where(id: record.id, state: "processing").delete_all
      raise
    end
  end

  def claim_key(operation, key, digest)
    attrs = { user_id: current_user.id, operation:, key: }
    record = IdempotencyRecord.find_by(attrs)
    if record.nil?
      begin
        return IdempotencyRecord.create!(attrs.merge(request_hash: digest, state: "processing", expires_at: Clock.now + IdempotencyRecord::RETENTION))
      rescue ActiveRecord::RecordNotUnique
        record = IdempotencyRecord.find_by!(attrs)
      end
    end

    if record.request_hash != digest
      raise DomainError.conflict("Idempotency-Key was already used with a different payload.", code: "idempotency_key_reused")
    elsif record.state == "completed"
      response.headers["Idempotent-Replayed"] = "true"
      render json: record.response_body, status: record.response_status
      record
    elsif record.updated_at < Clock.now - STALE_PROCESSING && take_over_stale!(record)
      record
    else
      raise DomainError.conflict("A request with this Idempotency-Key is still being processed.", code: "idempotency_in_progress")
    end
  end

  # An attempt abandoned while processing (its request cannot still be alive:
  # the proxy times out after 30 s and statements after 15 s) may be resumed.
  # Compare-and-set on updated_at so only one concurrent retry wins.
  def take_over_stale!(record)
    taken = IdempotencyRecord.where(id: record.id, state: "processing", updated_at: record.updated_at)
                             .update_all(updated_at: Clock.now)
    taken == 1
  end

  def canonical_params
    sort = ->(v) { v.is_a?(Hash) ? v.sort_by { |k, _| k.to_s }.to_h.transform_values(&sort) : (v.is_a?(Array) ? v.map(&sort) : v) }
    params_hash = request.path_parameters.merge(request.request_parameters).deep_stringify_keys
    sort.call(params_hash.except("controller", "action", "format"))
  end
end
