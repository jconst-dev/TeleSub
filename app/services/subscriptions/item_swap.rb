module Subscriptions
  # Replaces the open items of a subscription with the ones in `selection`
  # effective on `on`. Unchanged items (same catalog reference) keep their
  # original price snapshot. Returns [removed_items, added_items].
  module ItemSwap
    module_function

    def call(subscription, selection, on:)
      open = subscription.items.reload.select(&:open?)
      wanted = selection.lines.index_by(&:catalog_ref)
      kept_refs = open.map(&:catalog_ref) & wanted.keys

      removed = open.reject { |i| kept_refs.include?(i.catalog_ref) }
      added_lines = wanted.except(*kept_refs).values
      raise DomainError.invalid("The requested change is identical to the current contract.", code: "no_change") if removed.empty? && added_lines.empty?

      removed.each { |item| item.update!(ends_on: on) }
      added = added_lines.map { |line| create_item!(subscription, line, starts_on: on) }

      base = selection.base_line
      subscription.update!(subscription_plan_id: base.kind == "plan" ? base.item.id : nil,
                           pack_id: base.kind == "pack" ? base.item.id : nil)
      [ removed, added ]
    end

    def create_item!(subscription, line, starts_on:)
      subscription.items.create!(
        kind: line.kind, description: line.description, unit_price_cents: line.unit_price_cents,
        subscription_plan_id: line.kind == "plan" ? line.item.id : nil,
        pack_id: line.kind == "pack" ? line.item.id : nil,
        additional_service_id: line.kind == "extra" ? line.item.id : nil,
        price_version: line.price_version, pack_version: line.pack_version,
        included_services: line.included_services, starts_on:, price_source: "catalog"
      )
    end
  end
end
