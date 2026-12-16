# Contracted line snapshot: description, unit price, currency and (for packs)
# the composition as contracted. Items cover [starts_on, ends_on); a change
# closes the old item and opens a new one instead of editing it.
class SubscriptionItem < ApplicationRecord
  KINDS = %w[plan pack extra].freeze

  belongs_to :subscription
  belongs_to :subscription_plan, optional: true
  belongs_to :pack, optional: true
  belongs_to :additional_service, optional: true
  belongs_to :price_version, optional: true
  belongs_to :pack_version, optional: true

  validates :kind, inclusion: { in: KINDS }
  validates :description, presence: true
  validates :unit_price_cents, numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than_or_equal_to: MoneyMath::MAX_CENTS }

  def base? = kind != "extra"
  def extra? = kind == "extra"
  def open? = ends_on.nil?

  def catalog_ref
    case kind
    when "plan" then [ "SubscriptionPlan", subscription_plan_id ]
    when "pack" then [ "Pack", pack_id ]
    else [ "AdditionalService", additional_service_id ]
    end
  end

  def included_service_ids = included_services.map { |s| s["id"] }
end
