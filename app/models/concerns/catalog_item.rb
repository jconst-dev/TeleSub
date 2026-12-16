# Shared behavior for sellable catalog entries (plans, packs, services):
# commercial status, dated immutable price versions and safe archiving.
module CatalogItem
  extend ActiveSupport::Concern

  STATUSES = %w[active archived].freeze

  included do
    has_many :price_versions, -> { order(:starts_on) }, as: :item, dependent: :restrict_with_exception

    validates :name, presence: true, length: { in: 2..120 }
    validates :status, inclusion: { in: STATUSES }
    validate :name_unique_case_insensitive

    normalizes :name, with: ->(value) { value.to_s.squish }

    scope :active, -> { where(status: "active") }
    scope :search, ->(term) { term.present? ? where("lower(name) LIKE ?", "%#{sanitize_sql_like(term.downcase)}%") : all }
  end

  def active? = status == "active"

  def price_version_on(date)
    return price_versions.find { |v| v.covers?(date) } if price_versions.loaded?

    price_versions.where("starts_on <= ? AND (ends_on IS NULL OR ends_on > ?)", date, date).first
  end

  def current_price_version = price_version_on(Clock.today)

  def contractable_on?(date) = active? && price_version_on(date).present?

  private

  def name_unique_case_insensitive
    return if name.blank?

    scope = self.class.where("lower(name) = ?", name.downcase)
    scope = scope.where.not(id: id) if persisted?
    errors.add(:name, :taken) if scope.exists?
  end
end
