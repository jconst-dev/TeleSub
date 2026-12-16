# Non-cumulative discount: percent (basis points) or fixed cents, limited to
# the eligible recurring subtotal, valid over [starts_on, ends_on).
class Discount < ApplicationRecord
  KINDS = %w[percent fixed].freeze
  SCOPES = %w[all SubscriptionPlan Pack AdditionalService].freeze

  belongs_to :created_by, class_name: "User", optional: true
  has_many :subscriptions, dependent: :restrict_with_exception

  normalizes :code, with: ->(value) { value.to_s.strip.upcase }

  validates :code, format: { with: /\A[A-Za-z0-9_-]{3,40}\z/ }
  validates :name, presence: true, length: { maximum: 120 }
  validates :kind, inclusion: { in: KINDS }
  validates :scope_type, inclusion: { in: SCOPES }
  validates :status, inclusion: { in: %w[active archived] }
  validates :starts_on, presence: true
  validates :percent_bp, numericality: { only_integer: true, in: 1..10_000 }, if: -> { kind == "percent" }
  validates :amount_cents, numericality: { only_integer: true, in: 1..MoneyMath::MAX_CENTS }, if: -> { kind == "fixed" }
  validate :value_matches_kind
  validate :scope_target
  validate :interval_valid
  validate :code_unique_case_insensitive

  def valid_on?(date) = status == "active" && starts_on <= date && (ends_on.nil? || ends_on > date)

  def applies_to?(item)
    return true if scope_type == "all"

    item.catalog_ref == [ scope_type, scope_id ]
  end

  # Discount in cents for an eligible subtotal; never exceeds it.
  def amount_for(eligible_cents)
    return 0 if eligible_cents <= 0

    raw = kind == "percent" ? MoneyMath.percent_of(eligible_cents, percent_bp) : amount_cents
    [ raw, eligible_cents ].min
  end

  private

  def value_matches_kind
    errors.add(:amount_cents, :present) if kind == "percent" && amount_cents.present?
    errors.add(:percent_bp, :present) if kind == "fixed" && percent_bp.present?
  end

  def scope_target
    if scope_type == "all"
      errors.add(:scope_id, :present) if scope_id.present?
    elsif SCOPES.include?(scope_type)
      errors.add(:scope_id, :invalid) unless scope_type.constantize.exists?(scope_id)
    end
  end

  def interval_valid
    errors.add(:ends_on, :invalid) if ends_on && starts_on && ends_on <= starts_on
  end

  def code_unique_case_insensitive
    return if code.blank?

    scope = Discount.where("lower(code) = ?", code.downcase)
    scope = scope.where.not(id: id) if persisted?
    errors.add(:code, :taken) if scope.exists?
  end
end
