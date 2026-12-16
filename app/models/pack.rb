class Pack < ApplicationRecord
  include CatalogItem

  has_many :pack_versions, -> { order(:version) }, dependent: :restrict_with_exception
  has_many :subscriptions, dependent: :restrict_with_exception

  validates :description, presence: true, length: { maximum: 255 }

  def pack_version_on(date)
    return pack_versions.find { |v| v.starts_on <= date && (v.ends_on.nil? || v.ends_on > date) } if pack_versions.loaded?

    pack_versions.where("starts_on <= ? AND (ends_on IS NULL OR ends_on > ?)", date, date).first
  end

  def current_pack_version = pack_version_on(Clock.today)
end
