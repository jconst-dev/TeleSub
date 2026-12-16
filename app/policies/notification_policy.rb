class NotificationPolicy < ApplicationPolicy
  def index? = user.customer?
  def update? = own_customer?(record.customer_id)

  class Scope < Scope
    def resolve = user.customer? ? scope.where(customer_id: user.customer_id) : scope.none
  end
end
