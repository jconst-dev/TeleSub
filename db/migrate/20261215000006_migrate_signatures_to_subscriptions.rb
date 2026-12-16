# Signatures become subscriptions with exactly one base product (plan XOR pack)
# enforced by the database. Legacy rows are migrated as `pending` contracts:
# the original system never billed anything, so no billing history is invented.
# Their line items carry the price observable at migration time, flagged as
# `legacy_migration`. Every ambiguity is written to the reconciliation table.
class MigrateSignaturesToSubscriptions < ActiveRecord::Migration[8.1]
  LOCAL_TODAY = "(now() AT TIME ZONE 'America/Sao_Paulo')::date".freeze

  def up
    rename_table :signatures, :subscriptions
    rename_column :subscriptions, :user_id, :customer_id
    remove_foreign_key :subscriptions, column: :customer_id
    add_foreign_key :subscriptions, :customers, column: :customer_id
    change_column_null :subscriptions, :subscription_plan_id, true

    change_table :subscriptions, bulk: true do |t|
      t.string :status, null: false, default: "pending"
      t.date :anchor_on
      t.integer :current_period_index
      t.date :current_period_start
      t.date :current_period_end
      t.date :activated_on
      t.date :suspended_on
      t.string :suspension_reason
      t.date :canceled_on
      t.string :cancellation_reason
      t.references :discount, foreign_key: true
      t.integer :legacy_total_cents
      t.boolean :legacy_migrated, null: false, default: false
      t.integer :lock_version, null: false, default: 0
      t.references :created_by, foreign_key: { to_table: :users }
    end

    create_table :subscription_items do |t|
      t.references :subscription, null: false, foreign_key: true
      t.string :kind, null: false
      t.references :subscription_plan, foreign_key: true
      t.references :pack, foreign_key: true
      t.references :additional_service, foreign_key: true
      t.references :price_version, foreign_key: true
      t.references :pack_version, foreign_key: true
      t.string :description, null: false
      t.integer :unit_price_cents, null: false
      t.string :currency, null: false, default: "BRL"
      t.jsonb :included_services, null: false, default: []
      t.date :starts_on, null: false
      t.date :ends_on
      t.string :price_source, null: false, default: "catalog"
      t.timestamps
    end
    add_check_constraint :subscription_items, "kind IN ('plan','pack','extra')", name: "subscription_items_kind_check"
    add_check_constraint :subscription_items,
      "(kind = 'plan' AND subscription_plan_id IS NOT NULL AND pack_id IS NULL AND additional_service_id IS NULL) OR " \
      "(kind = 'pack' AND pack_id IS NOT NULL AND subscription_plan_id IS NULL AND additional_service_id IS NULL) OR " \
      "(kind = 'extra' AND additional_service_id IS NOT NULL AND subscription_plan_id IS NULL AND pack_id IS NULL)",
      name: "subscription_items_reference_check"
    add_check_constraint :subscription_items, "unit_price_cents BETWEEN 0 AND 10000000", name: "subscription_items_price_range"
    add_check_constraint :subscription_items, "currency = 'BRL'", name: "subscription_items_currency_check"
    add_check_constraint :subscription_items, "ends_on IS NULL OR ends_on >= starts_on", name: "subscription_items_interval_check"
    add_check_constraint :subscription_items, "price_source IN ('catalog','legacy_migration')", name: "subscription_items_price_source_check"
    add_index :subscription_items, :subscription_id, unique: true, where: "ends_on IS NULL AND kind IN ('plan','pack')",
      name: "index_subscription_items_one_open_base"
    add_index :subscription_items, [ :subscription_id, :additional_service_id ], unique: true,
      where: "ends_on IS NULL AND kind = 'extra'", name: "index_subscription_items_unique_open_extra"

    backfill!

    remove_column :subscriptions, :totalValue
    drop_table :extra_services

    add_check_constraint :subscriptions, "num_nonnulls(subscription_plan_id, pack_id) = 1", name: "subscriptions_plan_xor_pack"
    add_check_constraint :subscriptions, "status IN ('pending','active','suspended','canceled')", name: "subscriptions_status_check"
    add_check_constraint :subscriptions,
      "status = 'pending' OR (status = 'canceled' AND activated_on IS NULL) OR (anchor_on IS NOT NULL AND activated_on IS NOT NULL AND current_period_start IS NOT NULL " \
      "AND current_period_end IS NOT NULL AND current_period_index IS NOT NULL)",
      name: "subscriptions_activation_fields"
    add_check_constraint :subscriptions, "current_period_end IS NULL OR current_period_end > current_period_start",
      name: "subscriptions_period_check"
    add_check_constraint :subscriptions, "(status = 'canceled') = (canceled_on IS NOT NULL)", name: "subscriptions_canceled_on_check"
    add_check_constraint :subscriptions, "(status = 'suspended') = (suspended_on IS NOT NULL)", name: "subscriptions_suspended_on_check"
    add_index :subscriptions, :status
    add_index :subscriptions, :current_period_end, where: "status = 'active'", name: "index_subscriptions_billing_due"
  end

  def down
    raise ActiveRecord::IrreversibleMigration,
      "Subscriptions cannot be folded back into signatures without losing data. Restore the pre-migration backup (docs/operations.md)."
  end

  private

  def reconcile(entity_type, issue, id_sql, details_sql, from_sql)
    execute <<~SQL
      INSERT INTO migration_reconciliation_entries (migration_name, entity_type, entity_id, issue, details)
      SELECT 'MigrateSignaturesToSubscriptions', '#{entity_type}', #{id_sql}, '#{issue}', #{details_sql} #{from_sql}
    SQL
  end

  def backfill!
    # The legacy total_value used `pack&.price || plan&.price`, so the pack was
    # the effective base product when both were set.
    reconcile "subscriptions", "plan_and_pack_both_set_pack_kept", "id",
      "jsonb_build_object('dropped_subscription_plan_id', subscription_plan_id, 'kept_pack_id', pack_id)",
      "FROM subscriptions WHERE pack_id IS NOT NULL AND subscription_plan_id IS NOT NULL"
    execute "UPDATE subscriptions SET subscription_plan_id = NULL WHERE pack_id IS NOT NULL AND subscription_plan_id IS NOT NULL"

    execute "UPDATE subscriptions SET legacy_migrated = true, status = 'pending', legacy_total_cents = round(\"totalValue\" * 100)::integer WHERE \"totalValue\" IS NOT NULL"
    execute "UPDATE subscriptions SET legacy_migrated = true, status = 'pending'"
    reconcile "subscriptions", "legacy_total_value_not_reproducible", "s.id",
      "jsonb_build_object('legacy_total_cents', s.legacy_total_cents, 'computed_total_cents', calc.total)",
      <<~SQL
        FROM subscriptions s
        JOIN LATERAL (
          SELECT COALESCE((SELECT pv.amount_cents FROM price_versions pv
                           WHERE pv.ends_on IS NULL AND ((pv.item_type = 'Pack' AND pv.item_id = s.pack_id)
                             OR (s.pack_id IS NULL AND pv.item_type = 'SubscriptionPlan' AND pv.item_id = s.subscription_plan_id))), 0)
               + COALESCE((SELECT sum(pv.amount_cents) FROM extra_services es
                           JOIN price_versions pv ON pv.item_type = 'AdditionalService' AND pv.item_id = es.additional_service_id AND pv.ends_on IS NULL
                           WHERE es.signature_id = s.id), 0) AS total
        ) calc ON true
        WHERE s.legacy_total_cents IS NOT NULL AND s.legacy_total_cents <> calc.total
      SQL

    execute <<~SQL
      INSERT INTO subscription_items (subscription_id, kind, subscription_plan_id, description, unit_price_cents, price_version_id, starts_on, price_source, created_at, updated_at)
      SELECT s.id, 'plan', p.id, p.name, pv.amount_cents, pv.id, #{LOCAL_TODAY}, 'legacy_migration', now(), now()
      FROM subscriptions s JOIN subscription_plans p ON p.id = s.subscription_plan_id
      JOIN price_versions pv ON pv.item_type = 'SubscriptionPlan' AND pv.item_id = p.id AND pv.ends_on IS NULL
      WHERE s.pack_id IS NULL
    SQL
    execute <<~SQL
      INSERT INTO subscription_items (subscription_id, kind, pack_id, pack_version_id, description, unit_price_cents, price_version_id, included_services, starts_on, price_source, created_at, updated_at)
      SELECT s.id, 'pack', k.id, kv.id, k.name, pv.amount_cents, pv.id,
             COALESCE((SELECT jsonb_agg(jsonb_build_object('id', a.id, 'name', a.name) ORDER BY a.id)
                       FROM pack_version_services pvs JOIN additional_services a ON a.id = pvs.additional_service_id
                       WHERE pvs.pack_version_id = kv.id), '[]'::jsonb),
             #{LOCAL_TODAY}, 'legacy_migration', now(), now()
      FROM subscriptions s JOIN packs k ON k.id = s.pack_id
      JOIN pack_versions kv ON kv.pack_id = k.id AND kv.ends_on IS NULL
      JOIN price_versions pv ON pv.item_type = 'Pack' AND pv.item_id = k.id AND pv.ends_on IS NULL
    SQL

    reconcile "subscriptions", "duplicate_extra_service_collapsed", "signature_id",
      "jsonb_build_object('additional_service_id', additional_service_id, 'occurrences', count(*))",
      "FROM extra_services GROUP BY signature_id, additional_service_id HAVING count(*) > 1"
    reconcile "subscriptions", "extra_included_in_pack_dropped", "es.signature_id",
      "jsonb_build_object('additional_service_id', es.additional_service_id)",
      <<~SQL
        FROM (SELECT DISTINCT signature_id, additional_service_id FROM extra_services) es
        JOIN subscriptions s ON s.id = es.signature_id
        JOIN pack_versions kv ON kv.pack_id = s.pack_id AND kv.ends_on IS NULL
        JOIN pack_version_services pvs ON pvs.pack_version_id = kv.id AND pvs.additional_service_id = es.additional_service_id
      SQL
    execute <<~SQL
      INSERT INTO subscription_items (subscription_id, kind, additional_service_id, description, unit_price_cents, price_version_id, starts_on, price_source, created_at, updated_at)
      SELECT es.signature_id, 'extra', a.id, a.name, pv.amount_cents, pv.id, #{LOCAL_TODAY}, 'legacy_migration', now(), now()
      FROM (SELECT DISTINCT signature_id, additional_service_id FROM extra_services) es
      JOIN subscriptions s ON s.id = es.signature_id
      JOIN additional_services a ON a.id = es.additional_service_id
      JOIN price_versions pv ON pv.item_type = 'AdditionalService' AND pv.item_id = a.id AND pv.ends_on IS NULL
      WHERE NOT EXISTS (
        SELECT 1 FROM pack_versions kv JOIN pack_version_services pvs ON pvs.pack_version_id = kv.id
        WHERE kv.pack_id = s.pack_id AND kv.ends_on IS NULL AND pvs.additional_service_id = es.additional_service_id
      )
    SQL
  end
end
