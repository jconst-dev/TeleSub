# Headless policy for administrative areas: settings, audit, jobs, reconciliation.
class AdminPolicy < ApplicationPolicy
  def settings? = admin?
  def update_settings? = admin?
  def audit? = admin?
  def jobs? = admin?
  def retry_job? = admin?
  def reconciliation? = admin?
  def reports? = staff?
end
