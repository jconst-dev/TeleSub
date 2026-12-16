# A dated composition of a pack. Published versions are never edited; a new
# composition closes the previous version and starts a new one.
class PackVersion < ApplicationRecord
  belongs_to :pack
  belongs_to :created_by, class_name: "User", optional: true
  has_many :pack_version_services, dependent: :destroy
  has_many :additional_services, -> { order(:id) }, through: :pack_version_services

  def service_ids = pack_version_services.map(&:additional_service_id)
end
