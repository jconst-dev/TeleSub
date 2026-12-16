# Errors raised by domain services and mapped to HTTP by the API layer.
class DomainError < StandardError
  attr_reader :code, :status, :details

  def initialize(message, code:, status:, details: {})
    super(message)
    @code = code
    @status = status
    @details = details
  end

  def self.invalid(message, code: "validation_failed", details: {}) = new(message, code:, status: :unprocessable_entity, details:)
  def self.conflict(message, code: "conflict", details: {}) = new(message, code:, status: :conflict, details:)
end
