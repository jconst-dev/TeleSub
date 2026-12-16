class IdempotencyRecord < ApplicationRecord
  RETENTION = 24.hours

  belongs_to :user

  scope :expired, -> { where("expires_at < ?", Clock.now) }
end
