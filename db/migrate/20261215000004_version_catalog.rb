# Catalog items gain a commercial status and immutable, dated price versions.
# Pack composition becomes versioned. Legacy decimal prices are converted to
# integer cents (half-up) and recorded as `legacy_migration` versions starting
# on the item's creation date; no historical price is invented.
class VersionCatalog < ActiveRecord::Migration[8.1]
  TABLES = %i[subscription_plans packs additional_services].freeze
  ITEM_TYPES = { subscription_plans: "SubscriptionPlan", packs: "Pack", additional_services: "AdditionalService" }.freeze
  LOCAL_DATE = "((%s AT TIME ZONE 'UTC') AT TIME ZONE 'America/Sao_Paulo')::date".freeze

  def up
    preflight!

    TABLES.each do |table|
      execute "UPDATE #{table} SET name = btrim(name)"
      change_column_null table, :name, false
      add_column table, :status, :string, null: false, default: "active"
      add_column table, :archived_at, :datetime
      add_column table, :lock_version, :integer, null: false, default: 0
      add_check_constraint table, "status IN ('active','archived')", name: "#{table}_status_check"
      add_check_constraint table, "char_length(name) BETWEEN 2 AND 120", name: "#{table}_name_length"
      add_index table, "lower(name)", unique: true, name: "index_#{table}_on_lower_name"
    end
    add_column :subscription_plans, :description, :string
    add_column :additional_services, :description, :string
    add_column :additional_services, :category, :string, null: false, default: "addon"
    add_check_constraint :additional_services, "category IN ('channel','addon')", name: "additional_services_category_check"

    create_table :price_versions do |t|
      t.string :item_type, null: false
      t.bigint :item_id, null: false
      t.integer :amount_cents, null: false
      t.string :currency, null: false, default: "BRL"
      t.date :starts_on, null: false
      t.date :ends_on
      t.string :source, null: false, default: "catalog"
      t.references :created_by, foreign_key: { to_table: :users }
      t.timestamps
    end
    add_index :price_versions, [ :item_type, :item_id, :starts_on ], unique: true
    add_check_constraint :price_versions, "item_type IN ('SubscriptionPlan','Pack','AdditionalService')", name: "price_versions_item_type_check"
    add_check_constraint :price_versions, "amount_cents BETWEEN 0 AND 10000000", name: "price_versions_amount_range"
    add_check_constraint :price_versions, "currency = 'BRL'", name: "price_versions_currency_check"
    add_check_constraint :price_versions, "ends_on IS NULL OR ends_on > starts_on", name: "price_versions_interval_check"
    add_check_constraint :price_versions, "source IN ('catalog','legacy_migration','seed')", name: "price_versions_source_check"
    execute <<~SQL
      ALTER TABLE price_versions ADD CONSTRAINT price_versions_no_overlap
      EXCLUDE USING gist (item_type WITH =, item_id WITH =, daterange(starts_on, ends_on, '[)') WITH &&)
    SQL

    create_table :pack_versions do |t|
      t.references :pack, null: false, foreign_key: true
      t.integer :version, null: false
      t.date :starts_on, null: false
      t.date :ends_on
      t.references :created_by, foreign_key: { to_table: :users }
      t.timestamps
    end
    add_index :pack_versions, [ :pack_id, :version ], unique: true
    add_check_constraint :pack_versions, "ends_on IS NULL OR ends_on > starts_on", name: "pack_versions_interval_check"
    execute <<~SQL
      ALTER TABLE pack_versions ADD CONSTRAINT pack_versions_no_overlap
      EXCLUDE USING gist (pack_id WITH =, daterange(starts_on, ends_on, '[)') WITH &&)
    SQL

    create_table :pack_version_services do |t|
      t.references :pack_version, null: false, foreign_key: { on_delete: :cascade }
      t.references :additional_service, null: false, foreign_key: true
    end
    add_index :pack_version_services, [ :pack_version_id, :additional_service_id ], unique: true, name: "index_pack_version_services_unique"

    backfill!

    TABLES.each { |table| remove_column table, :price }
    drop_table :pack_services

    install_immutability_triggers
  end

  def down
    execute "DROP TRIGGER IF EXISTS price_versions_immutable ON price_versions"
    execute "DROP FUNCTION IF EXISTS telesub_price_versions_immutable()"

    create_table :pack_services do |t|
      t.references :additional_service, null: false, foreign_key: true
      t.references :pack, null: false, foreign_key: true
      t.timestamps
    end
    TABLES.each { |table| add_column table, :price, :decimal }
    ITEM_TYPES.each do |table, type|
      execute <<~SQL
        UPDATE #{table} t SET price = pv.amount_cents / 100.0
        FROM price_versions pv WHERE pv.item_type = '#{type}' AND pv.item_id = t.id AND pv.ends_on IS NULL
      SQL
    end
    execute <<~SQL
      INSERT INTO pack_services (additional_service_id, pack_id, created_at, updated_at)
      SELECT pvs.additional_service_id, pv.pack_id, now(), now()
      FROM pack_version_services pvs JOIN pack_versions pv ON pv.id = pvs.pack_version_id
      WHERE pv.ends_on IS NULL
    SQL
    drop_table :pack_version_services
    drop_table :pack_versions
    drop_table :price_versions
    remove_check_constraint :additional_services, name: "additional_services_category_check"
    remove_column :additional_services, :category
    remove_column :additional_services, :description
    remove_column :subscription_plans, :description
    TABLES.each do |table|
      remove_index table, name: "index_#{table}_on_lower_name"
      remove_check_constraint table, name: "#{table}_name_length"
      remove_check_constraint table, name: "#{table}_status_check"
      remove_column table, :lock_version
      remove_column table, :archived_at
      remove_column table, :status
      change_column_null table, :name, true
    end
  end

  private

  def preflight!
    checks = TABLES.flat_map do |table|
      [
        "SELECT '#{table}' AS t, id, 'missing_name' AS issue FROM #{table} WHERE name IS NULL OR btrim(name) = ''",
        "SELECT '#{table}', id, 'missing_price' FROM #{table} WHERE price IS NULL",
        "SELECT '#{table}', id, 'negative_or_oversized_price' FROM #{table} WHERE price < 0 OR price > 100000",
        "SELECT '#{table}', a.id, 'duplicate_normalized_name' FROM #{table} a WHERE EXISTS " \
          "(SELECT 1 FROM #{table} b WHERE b.id <> a.id AND lower(btrim(b.name)) = lower(btrim(a.name)))"
      ]
    end
    problems = select_all(checks.join(" UNION ALL ")).to_a
    return if problems.empty?

    raise ActiveRecord::MigrationError,
      "#{problems.size} legacy catalog rows violate v1 rules: " \
      "#{problems.map { |r| "#{r['t']}##{r['id']}:#{r['issue']}" }.join(', ')}. Fix manually (docs/migration.md) and rerun."
  end

  def backfill!
    ITEM_TYPES.each do |table, type|
      execute <<~SQL
        INSERT INTO migration_reconciliation_entries (migration_name, entity_type, entity_id, issue, details)
        SELECT 'VersionCatalog', '#{table}', id, 'price_rounded_to_cents',
               jsonb_build_object('legacy_price', price::text, 'amount_cents', round(price * 100)::bigint)
        FROM #{table} WHERE price * 100 <> round(price * 100)
      SQL
      execute <<~SQL
        INSERT INTO price_versions (item_type, item_id, amount_cents, currency, starts_on, source, created_at, updated_at)
        SELECT '#{type}', id, round(price * 100)::integer, 'BRL', #{format(LOCAL_DATE, 'created_at')}, 'legacy_migration', now(), now()
        FROM #{table}
      SQL
    end

    execute <<~SQL
      INSERT INTO pack_versions (pack_id, version, starts_on, created_at, updated_at)
      SELECT id, 1, #{format(LOCAL_DATE, 'created_at')}, now(), now() FROM packs
    SQL
    execute <<~SQL
      INSERT INTO migration_reconciliation_entries (migration_name, entity_type, entity_id, issue, details)
      SELECT 'VersionCatalog', 'packs', pack_id, 'duplicate_pack_service_removed',
             jsonb_build_object('additional_service_id', additional_service_id, 'occurrences', count(*))
      FROM pack_services GROUP BY pack_id, additional_service_id HAVING count(*) > 1
    SQL
    execute <<~SQL
      INSERT INTO pack_version_services (pack_version_id, additional_service_id)
      SELECT DISTINCT pv.id, ps.additional_service_id
      FROM pack_services ps JOIN pack_versions pv ON pv.pack_id = ps.pack_id AND pv.version = 1
    SQL
  end

  def install_immutability_triggers
    execute <<~SQL
      CREATE FUNCTION telesub_price_versions_immutable() RETURNS trigger AS $$
      BEGIN
        IF TG_OP = 'DELETE' THEN
          -- The application may pin its commercial date per transaction
          -- (SET LOCAL telesub.today) so tests with a frozen clock agree.
          IF OLD.starts_on <= COALESCE(NULLIF(current_setting('telesub.today', true), '')::date,
                                       (now() AT TIME ZONE 'America/Sao_Paulo')::date) THEN
            RAISE EXCEPTION 'price version % already took effect and cannot be deleted', OLD.id USING ERRCODE = 'check_violation';
          END IF;
          RETURN OLD;
        END IF;
        IF NEW.amount_cents <> OLD.amount_cents OR NEW.currency <> OLD.currency OR NEW.starts_on <> OLD.starts_on
           OR NEW.item_type <> OLD.item_type OR NEW.item_id <> OLD.item_id OR NEW.source <> OLD.source THEN
          RAISE EXCEPTION 'price version % is immutable; publish a new version instead', OLD.id USING ERRCODE = 'check_violation';
        END IF;
        RETURN NEW;
      END;
      $$ LANGUAGE plpgsql;

      CREATE TRIGGER price_versions_immutable BEFORE UPDATE OR DELETE ON price_versions
      FOR EACH ROW EXECUTE FUNCTION telesub_price_versions_immutable();
    SQL
  end
end
