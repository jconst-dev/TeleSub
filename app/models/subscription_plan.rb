class SubscriptionPlan < ApplicationRecord
  include CatalogItem

  has_many :subscriptions, dependent: :restrict_with_exception
  validates :description, length: { maximum: 255 }
end
