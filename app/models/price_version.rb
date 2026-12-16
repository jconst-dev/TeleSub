# Immutable published price for one catalog item over [starts_on, ends_on).
# The database rejects overlaps (exclusion constraint) and edits to amounts.
class PriceVersion < ApplicationRecord
  SOURCES = %w[catalog legacy_migration seed].freeze

  belongs_to :item, polymorphic: true
  belongs_to :created_by, class_name: "User", optional: true

  validates :amount_cents, numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than_or_equal_to: MoneyMath::MAX_CENTS }
  validates :currency, inclusion: { in: [ MoneyMath::CURRENCY ] }
  validates :starts_on, presence: true
  validates :source, inclusion: { in: SOURCES }
  validate :interval_valid

  def covers?(date) = starts_on <= date && (ends_on.nil? || ends_on > date)

  private

  def interval_valid
    errors.add(:ends_on, :invalid) if ends_on && starts_on && ends_on <= starts_on
  end
end
