class CustomerPolicy < ApplicationPolicy
  def index? = staff?
  def show? = staff? || own_customer?(record.id)
  def create? = staff?
  def update? = staff?
  def destroy? = staff?

  class Scope < Scope
    def resolve = user.staff? ? scope.all : scope.where(id: user.customer_id)
  end
end
