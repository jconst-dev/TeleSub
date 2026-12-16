# Plans, packs and services. Everyone signed in can read the active catalog;
# only admins change it.
class CatalogPolicy < ApplicationPolicy
  def index? = true
  def show? = staff? || record.active?
  def create? = admin?
  def update? = admin?
  def destroy? = admin?
  def publish_price? = admin?
  def publish_composition? = admin?
  def archive? = admin?
  def restore? = admin?

  class Scope < Scope
    def resolve = user.staff? ? scope.all : scope.active
  end
end
