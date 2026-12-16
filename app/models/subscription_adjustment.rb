# One-off proration charge or demo credit, billed on the next invoice.
# Credits never become real refunds.
class SubscriptionAdjustment < ApplicationRecord
  belongs_to :subscription
  belongs_to :subscription_change, optional: true
  belongs_to :invoice, optional: true
  belongs_to :invoice_item, optional: true

  scope :unbilled, -> { where(invoice_id: nil) }
end
