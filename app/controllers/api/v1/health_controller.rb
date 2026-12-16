module Api
  module V1
    # Liveness says the process answers; readiness checks the database and
    # pending migrations. Neither exposes versions, hosts or error details.
    class HealthController < ApplicationController
      def live = render(json: { status: "ok" })

      def ready
        ActiveRecord::Base.connection.select_value("SELECT 1")
        pending = ActiveRecord::Base.connection_pool.migration_context.needs_migration?
        return render(json: { status: "unavailable", checks: { database: "ok", migrations: "pending" } }, status: :service_unavailable) if pending

        render json: { status: "ok", checks: { database: "ok", migrations: "ok" } }
      rescue StandardError
        render json: { status: "unavailable", checks: { database: "error" } }, status: :service_unavailable
      end
    end
  end
end
