module Catalog
  # Catalog maintenance. Item rows are locked FOR UPDATE, which waits for any
  # contract creation holding FOR SHARE locks on the same rows.
  module Admin
    MODELS = { "plans" => SubscriptionPlan, "packs" => Pack, "services" => AdditionalService }.freeze

    module_function

    def create!(model, attributes:, price_cents:, actor:, service_ids: nil, starts_on: Clock.today)
      Transactional.run do
        item = model.create!(attributes)
        publish_price!(item, amount_cents: price_cents, starts_on:, actor:, lock: false)
        publish_composition!(item, service_ids: service_ids || [], starts_on:, actor:, lock: false) if item.is_a?(Pack)
        AuditEvent.record!("catalog.created", target: item, actor:, metadata: { price_cents: })
        item
      end
    end

    def update!(item, attributes:, actor:)
      Transactional.run do
        item.lock!
        item.update!(attributes)
        AuditEvent.record!("catalog.updated", target: item, actor:, metadata: { fields: attributes.keys })
        item
      end
    end

    # Publishes a new immutable price starting on starts_on (today or later).
    # The open version is closed at that date. Retroactive prices are refused.
    def publish_price!(item, amount_cents:, starts_on:, actor:, lock: true)
      raise DomainError.invalid("Invalid price.", code: "invalid_price") unless MoneyMath.valid_cents?(amount_cents)
      raise DomainError.invalid("Prices cannot start in the past.", code: "retroactive_price") if starts_on < Clock.today

      Transactional.run do
        item.lock! if lock
        open_version = item.price_versions.reload.find { |v| v.ends_on.nil? }
        if open_version
          if starts_on <= open_version.starts_on
            raise DomainError.conflict("A price starting on or after #{open_version.starts_on} already exists.", code: "price_overlap")
          end
          open_version.update!(ends_on: starts_on)
        end
        version = item.price_versions.create!(amount_cents:, starts_on:, created_by: actor, source: "catalog")
        AuditEvent.record!("catalog.price_published", target: item, actor:, metadata: { amount_cents:, starts_on: }) if lock
        version
      end
    end

    def publish_composition!(pack, service_ids:, starts_on:, actor:, lock: true)
      ids = Array(service_ids).map { |raw| Integer(raw.to_s, 10) }
      raise DomainError.invalid("Duplicate services in pack.", code: "duplicate_services") if ids.uniq.size != ids.size
      raise DomainError.invalid("Compositions cannot start in the past.", code: "retroactive_composition") if starts_on < Clock.today

      Transactional.run do
        pack.lock! if lock
        services = AdditionalService.where(id: ids).to_a
        missing = ids - services.map(&:id)
        raise DomainError.invalid("Unknown services: #{missing.join(', ')}", code: "unknown_extras") if missing.any?
        archived = services.reject(&:active?).map(&:id)
        raise DomainError.invalid("Archived services cannot be added: #{archived.join(', ')}", code: "unavailable_item") if archived.any?

        current = pack.pack_versions.reload.find { |v| v.ends_on.nil? }
        if current
          raise DomainError.conflict("A composition starting on or after #{current.starts_on} exists.", code: "composition_overlap") if starts_on <= current.starts_on

          current.update!(ends_on: starts_on)
        end
        version = pack.pack_versions.create!(version: (current&.version || 0) + 1, starts_on:, created_by: actor)
        ids.each { |id| version.pack_version_services.create!(additional_service_id: id) }
        AuditEvent.record!("catalog.composition_published", target: pack, actor:, metadata: { service_ids: ids, starts_on: }) if lock
        version
      end
    rescue ArgumentError, TypeError
      raise DomainError.invalid("Service ids must be integers.", code: "invalid_extras")
    end

    def set_status!(item, status:, actor:)
      Transactional.run do
        item.lock!
        item.update!(status:, archived_at: status == "archived" ? Clock.now : nil)
        AuditEvent.record!("catalog.#{status == 'archived' ? 'archived' : 'restored'}", target: item, actor:)
        item
      end
    end

    # Hard delete is only possible for items never contracted and never part
    # of a pack. Anything referenced must be archived instead.
    def destroy!(item, actor:)
      Transactional.run do
        ActiveRecord::Base.connection.execute(ActiveRecord::Base.sanitize_sql_array([ "SET LOCAL telesub.today = ?", Clock.today.iso8601 ]))
        item.lock!
        referenced = SubscriptionItem.where(item_column(item) => item.id).exists? ||
                     (item.is_a?(AdditionalService) && PackVersionService.where(additional_service_id: item.id).exists?)
        raise DomainError.conflict("Item is referenced by contracts or packs; archive it instead.", code: "item_referenced") if referenced

        item.pack_versions.destroy_all if item.is_a?(Pack)
        PriceVersion.where(item:).delete_all
        item.destroy!
        AuditEvent.record!("catalog.deleted", target: item, actor:)
      end
    rescue ActiveRecord::StatementInvalid => e
      raise unless e.cause.is_a?(PG::CheckViolation)

      raise DomainError.conflict("Item has prices already in effect; archive it instead.", code: "item_referenced")
    end

    def item_column(item)
      { SubscriptionPlan => :subscription_plan_id, Pack => :pack_id, AdditionalService => :additional_service_id }.fetch(item.class)
    end
  end
end
