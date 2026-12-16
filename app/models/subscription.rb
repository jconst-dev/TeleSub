# A customer's contract for exactly one base product (plan XOR pack, enforced
# by a CHECK constraint) plus distinct extras. Prices live in item snapshots,
# so catalog changes never alter an existing contract.
class Subscription < ApplicationRecord
  STATUSES = %w[pending active suspended canceled].freeze

  belongs_to :customer
  belongs_to :subscription_plan, optional: true
  belongs_to :pack, optional: true
  belongs_to :discount, optional: true
  belongs_to :created_by, class_name: "User", optional: true

  has_many :items, -> { order(:id) }, class_name: "SubscriptionItem", dependent: :restrict_with_exception
  has_many :changes_log, -> { order(:id) }, class_name: "SubscriptionChange", dependent: :restrict_with_exception
  has_many :adjustments, class_name: "SubscriptionAdjustment", dependent: :restrict_with_exception
  has_many :invoices, dependent: :restrict_with_exception

  validates :status, inclusion: { in: STATUSES }
  validate :exactly_one_base_product

  STATUSES.each { |s| define_method(:"#{s}?") { status == s } }

  def open_items = items.select { |i| i.ends_on.nil? }
  def base_item = open_items.find(&:base?)
  def recurring_cents = open_items.sum(&:unit_price_cents)
  def scheduled_change = changes_log.find(&:scheduled?)

  private

  def exactly_one_base_product
    return if [ subscription_plan_id, pack_id ].compact.size == 1

    errors.add(:base, :plan_xor_pack)
  end
end
