# Contract history entry. `scheduled` rows are pending end-of-cycle changes
# (at most one per subscription, enforced by a partial unique index).
class SubscriptionChange < ApplicationRecord
  ACTIONS = %w[create activate change suspend reactivate cancel schedule_change schedule_cancel discard_scheduled migrate].freeze

  belongs_to :subscription
  belongs_to :actor, class_name: "User", optional: true
  has_many :adjustments, class_name: "SubscriptionAdjustment", dependent: :restrict_with_exception

  validates :action, inclusion: { in: ACTIONS }
  validates :reason, length: { maximum: 500 }

  def scheduled? = status == "scheduled"
end
