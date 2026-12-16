# Deny by default. Every API action calls `authorize`, and every collection
# goes through `policy_scope` (enforced by verify_authorized/verify_policy_scoped).
class ApplicationPolicy
  attr_reader :user, :record

  def initialize(user, record)
    raise Pundit::NotAuthorizedError, "authentication required" unless user

    @user = user
    @record = record
  end

  %i[index? show? create? update? destroy?].each { |name| define_method(name) { false } }

  private

  def admin? = user.admin?
  def staff? = user.staff?
  def own_customer?(customer_id) = user.customer? && user.customer_id.present? && user.customer_id == customer_id

  class Scope
    def initialize(user, scope)
      raise Pundit::NotAuthorizedError, "authentication required" unless user

      @user = user
      @scope = scope
    end

    def resolve = scope.none

    private

    attr_reader :user, :scope
  end
end
