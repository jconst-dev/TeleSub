class DiscountPolicy < ApplicationPolicy
  def index? = staff?
  def show? = staff?
  def create? = admin?
  def update? = admin?

  class Scope < Scope
    def resolve = user.staff? ? scope.all : scope.none
  end
end
