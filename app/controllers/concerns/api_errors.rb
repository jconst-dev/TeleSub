# Uniform JSON errors: { error: { code, message, details, request_id } }.
module ApiErrors
  extend ActiveSupport::Concern

  included do
    rescue_from StandardError, with: :render_internal_error
    rescue_from ActiveRecord::StatementInvalid, with: :render_statement_invalid
    rescue_from ActiveRecord::RecordNotFound, with: ->(_) { render_error(:not_found, "not_found", "Resource not found.") }
    rescue_from ActiveRecord::RecordInvalid, with: :render_record_invalid
    rescue_from ActiveRecord::RecordNotUnique, with: ->(_) { render_error(:conflict, "duplicate", "A record with the same unique value already exists.") }
    rescue_from ActiveRecord::StaleObjectError, with: ->(_) { render_error(:conflict, "stale_object", "The record was changed by someone else. Reload and try again.") }
    rescue_from ActiveRecord::RecordNotDestroyed, with: ->(_) { render_error(:conflict, "not_destroyed", "The record cannot be deleted.") }
    rescue_from ActiveRecord::DeleteRestrictionError, with: ->(_) { render_error(:conflict, "referenced", "The record is referenced by other records.") }
    # Only ParameterMissing has a message safe to return (it names the key);
    # parser errors quote the request body, so they get a fixed message.
    rescue_from ActionController::ParameterMissing, with: ->(e) { render_error(:bad_request, "bad_request", e.message.truncate(200)) }
    rescue_from ActionController::BadRequest, ActionDispatch::Http::Parameters::ParseError,
                with: ->(_) { render_error(:bad_request, "bad_request", "Malformed request.") }
    rescue_from ActionController::InvalidAuthenticityToken, with: ->(_) { render_error(:forbidden, "csrf_invalid", "Missing or invalid CSRF token.") }
    rescue_from Pundit::NotAuthorizedError, with: ->(_) { render_error(:forbidden, "forbidden", "You are not allowed to perform this action.") }
    rescue_from DomainError, with: ->(e) { render_error(e.status, e.code, e.message, e.details) }
  end

  private

  def render_error(status, code, message, details = {})
    render json: { error: { code:, message:, details:, request_id: request.request_id } }, status:
  end

  def render_record_invalid(exception)
    errors = exception.record.errors
    render_error(:unprocessable_entity, "validation_failed", errors.full_messages.to_sentence.presence || "Invalid record.",
                 { fields: errors.to_hash(true).transform_values { |v| v.uniq } })
  end

  def render_statement_invalid(exception)
    case exception.cause
    when PG::CheckViolation, PG::ExclusionViolation, PG::NotNullViolation, PG::ForeignKeyViolation
      Rails.logger.warn("constraint violation: #{exception.cause.class}: #{exception.cause.message.lines.first}")
      render_error(:unprocessable_entity, "constraint_violation", "The data violates a database integrity rule.")
    when PG::QueryCanceled
      render_error(:service_unavailable, "timeout", "The operation timed out. Try again.")
    else
      render_internal_error(exception)
    end
  end

  def render_internal_error(exception)
    raise exception if Rails.env.test? && ENV["API_RESCUE_500"].blank?

    Rails.error.report(exception, handled: true)
    Rails.logger.error("#{exception.class}: #{exception.message}\n#{exception.backtrace&.first(8)&.join("\n")}")
    render_error(:internal_server_error, "internal_error", "Unexpected error.")
  end
end
