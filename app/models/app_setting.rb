# Singleton row (id = 1, enforced by a CHECK constraint).
class AppSetting < ApplicationRecord
  belongs_to :updated_by, class_name: "User", optional: true

  validates :invoice_due_days, numericality: { only_integer: true, in: 1..60 }
  validates :suspension_grace_days, numericality: { only_integer: true, in: 0..120 }
  validates :billing_catch_up_limit, numericality: { only_integer: true, in: 1..24 }

  # The row is created by a migration; this only recreates it on a database
  # loaded from structure.sql. ON CONFLICT DO NOTHING keeps concurrent callers
  # inside a transaction from aborting it with a unique violation.
  def self.instance
    find_by(id: 1) || begin
      insert_all([ { id: 1 } ], unique_by: :id, record_timestamps: true)
      find(1)
    end
  end
end
