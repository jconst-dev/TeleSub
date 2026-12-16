module Api
  module V1
    # Administrative areas: settings, audit log, failed jobs, migration
    # reconciliation report.
    class AdminController < BaseController
      def settings
        authorize :admin, :settings?
        render json: Serialize.settings(AppSetting.instance)
      end

      def update_settings
        authorize :admin, :update_settings?
        setting = AppSetting.instance
        setting.update!(params.require(:settings).permit(:invoice_due_days, :auto_suspend_enabled, :suspension_grace_days, :billing_catch_up_limit)
                              .merge(updated_by: current_user))
        AuditEvent.record!("settings.updated", target: setting, metadata: setting.saved_changes.except("updated_at", "updated_by_id"))
        render json: Serialize.settings(setting)
      end

      def audit_events
        authorize :admin, :audit?
        scope = AuditEvent.order(id: :desc)
        scope = scope.where(action: params[:action_name]) if params[:action_name].present?
        scope = scope.where(target_type: params[:target_type]) if params[:target_type].present?
        scope = scope.where(target_id: params[:target_id]) if params[:target_id].present?
        scope = scope.where(actor_id: params[:actor_id]) if params[:actor_id].present?
        render_page(scope, Serialize.method(:audit_event))
      end

      def failed_jobs
        authorize :admin, :jobs?
        scope = SolidQueue::FailedExecution.includes(:job).order(id: :desc)
        render_page(scope, lambda { |f|
          { id: f.id, job_id: f.job_id, class_name: f.job.class_name, queue: f.job.queue_name,
            error: failure_summary(f.error), failed_at: f.created_at.iso8601 }
        })
      end

      def retry_job
        authorize :admin, :retry_job?
        failed = SolidQueue::FailedExecution.find(params[:id])
        failed.retry
        AuditEvent.record!("job.retried", metadata: { job_id: failed.job_id })
        head :accepted
      end

      # Operational snapshot for the admin panel and monitoring scripts.
      def metrics
        authorize :admin, :jobs?
        heartbeat = SolidQueue::Process.where(kind: "Worker").maximum(:last_heartbeat_at)
        oldest_ready = SolidQueue::ReadyExecution.minimum(:created_at)
        last_billing = AuditEvent.where(action: "billing.run").order(id: :desc).first
        render json: {
          worker: { alive: heartbeat.present? && heartbeat > 5.minutes.ago, last_heartbeat_at: heartbeat&.iso8601 },
          jobs: { ready: SolidQueue::ReadyExecution.count, scheduled: SolidQueue::ScheduledExecution.count,
                  failed: SolidQueue::FailedExecution.count,
                  oldest_ready_seconds: oldest_ready && (Time.current - oldest_ready).to_i },
          billing: { last_run_at: last_billing&.created_at&.iso8601, last_run: last_billing&.metadata&.slice("date", "processed", "invoices") }
        }
      end

      def reconciliation
        authorize :admin, :reconciliation?
        render_page(MigrationReconciliationEntry.order(:id), lambda { |e|
          { id: e.id, migration: e.migration_name, entity_type: e.entity_type, entity_id: e.entity_id,
            issue: e.issue, details: e.details, created_at: e.created_at.iso8601 }
        })
      end

      private

      # Solid Queue stores the error as a hash (exception_class, message,
      # backtrace); expose one readable line.
      def failure_summary(error)
        text = error.is_a?(Hash) ? error.values_at("exception_class", "message").compact.join(": ") : error.to_s
        text.lines.first.to_s.strip.truncate(300)
      end
    end
  end
end
