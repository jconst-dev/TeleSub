# In-app notification for a customer. dedup_key is unique, so repeated jobs or
# retries cannot notify the same event twice.
class Notification < ApplicationRecord
  KINDS = %w[invoice_issued invoice_overdue payment_succeeded payment_failed subscription_changed].freeze

  belongs_to :customer

  scope :unread, -> { where(read_at: nil) }

  # Inserted inside the caller's transaction, so a rollback never leaves a
  # notification for an operation that did not happen.
  def self.deliver!(customer:, kind:, title:, body:, dedup_key:, data: {})
    result = insert_all(
      [ { customer_id: customer.id, kind:, title:, body:, dedup_key:, data:, created_at: Clock.now, updated_at: Clock.now } ],
      unique_by: :dedup_key, returning: [ :id ]
    )
    id = result.rows.first&.first
    NotificationEmailJob.perform_later(id) if id && NotificationEmailJob.enabled?
    id
  end
end
