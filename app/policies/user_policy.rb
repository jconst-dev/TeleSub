class UserPolicy < ApplicationPolicy
  def index? = admin?
  def show? = admin?
  def create? = admin?
  def update? = admin? && record.id != user.id

  class Scope < Scope
    def resolve = user.admin? ? scope.all : scope.none
  end
end
