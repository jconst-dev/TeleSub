# Append-only at the application and database level (UPDATE/DELETE are
# rejected by a trigger). Not cryptographically tamper-proof.
class AuditEvent < ApplicationRecord
  belongs_to :actor, class_name: "User", optional: true

  SENSITIVE_KEYS = /pass|token|secret|cookie|digest|authorization/i

  def readonly? = persisted?

  def self.record!(action, target: nil, metadata: {}, actor: Current.user)
    create!(
      actor:, actor_role: actor&.role, action:,
      target_type: target&.class&.name, target_id: target&.id,
      request_id: Current.request_id, ip_address: Current.ip_address,
      metadata: scrub(metadata)
    )
  end

  def self.scrub(value)
    case value
    when Hash then value.to_h { |k, v| [ k, k.to_s.match?(SENSITIVE_KEYS) ? "[FILTERED]" : scrub(v) ] }
    when Array then value.map { |v| scrub(v) }
    else value
    end
  end
end
