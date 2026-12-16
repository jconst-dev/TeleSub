# A sellable service: a TV channel or an add-on. No broadcaster integration.
class AdditionalService < ApplicationRecord
  include CatalogItem

  CATEGORIES = %w[channel addon].freeze

  has_many :pack_version_services, dependent: :restrict_with_exception
  has_many :subscription_items, dependent: :restrict_with_exception

  validates :category, inclusion: { in: CATEGORIES }
  validates :description, length: { maximum: 255 }
end
