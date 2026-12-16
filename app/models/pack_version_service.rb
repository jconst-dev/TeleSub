class PackVersionService < ApplicationRecord
  belongs_to :pack_version
  belongs_to :additional_service
end
