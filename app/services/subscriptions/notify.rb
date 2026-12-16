module Subscriptions
  module Notify
    module_function

    def changed(subscription, body, change)
      Notification.deliver!(
        customer: subscription.customer, kind: "subscription_changed",
        dedup_key: "subscription_changed:#{change.id}:#{change.status}",
        title: "Assinatura ##{subscription.id} atualizada", body:,
        data: { subscription_id: subscription.id, change_id: change.id }
      )
    end
  end
end
