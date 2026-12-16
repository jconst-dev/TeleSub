class MigrationReconciliationEntry < ApplicationRecord
  def readonly? = persisted?
end
