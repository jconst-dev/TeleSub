# Attendants and admins operate contracts. Customers read their own and may
# request end-of-cycle changes or cancellation; immediate (prorated) changes,
# activation, suspension and reactivation are staff-only. A customer cannot
# undo or replace a change that staff scheduled (e.g. a cancellation for
# non-payment); their own requests they may withdraw.
class SubscriptionPolicy < ApplicationPolicy
  def index? = true
  def show? = staff? || own_customer?(record.customer_id)
  def create? = staff?
  def quote? = true
  def activate? = staff?
  def change_immediately? = staff?
  def schedule_change? = staff? || (own_customer?(record.customer_id) && scheduled_by_customer_or_none?)
  def cancel_now? = staff?
  def schedule_cancel? = staff? || own_customer?(record.customer_id)
  def discard_scheduled? = staff? || (own_customer?(record.customer_id) && scheduled_by_customer_or_none?)
  def suspend? = staff?
  def reactivate? = staff?

  private

  def scheduled_by_customer_or_none?
    change = record.scheduled_change
    change.nil? || change.actor_id == user.id
  end

  public

  class Scope < Scope
    def resolve = user.staff? ? scope.all : scope.where(customer_id: user.customer_id)
  end
end
