# Verifies the v1 migrations against a disposable copy of the original schema
# filled with synthetic legacy data. Never point this at a real database: it
# drops and recreates the database named by LEGACY_CHECK_DB.
namespace :telesub do
  desc "Migrate a disposable legacy-schema database and assert the reconciliation results"
  task verify_legacy_migration: :environment do
    abort "Refusing to run in production" if Rails.env.production?

    db_name = ENV.fetch("LEGACY_CHECK_DB", "telesub_legacy_check")
    abort "LEGACY_CHECK_DB must end with _legacy_check" unless db_name.end_with?("_legacy_check")

    base = ActiveRecord::Base.connection_db_config.configuration_hash
    config = base.merge(database: db_name)
    ActiveRecord::Base.establish_connection(base.merge(database: "postgres"))
    ActiveRecord::Base.connection.drop_database(db_name)
    ActiveRecord::Base.connection.create_database(db_name)
    ActiveRecord::Base.establish_connection(config)

    ActiveRecord::Migration.suppress_messages do
      load Rails.root.join("test/fixtures/files/legacy_schema.rb")
      ActiveRecord::Base.connection.execute(Rails.root.join("test/fixtures/files/legacy_sample_data.sql").read)
      ActiveRecord::MigrationContext.new(Rails.root.join("db/migrate")).migrate
    end

    conn = ActiveRecord::Base.connection
    check = lambda do |label, actual, expected|
      ok = actual == expected
      puts format("%-58s %s", label, ok ? "OK" : "FAIL (expected #{expected.inspect}, got #{actual.inspect})")
      ok
    end

    issues = conn.select_rows("SELECT entity_type, entity_id, issue FROM migration_reconciliation_entries ORDER BY entity_type, entity_id, issue")
    results = [
      check.call("customers preserved (ids)", conn.select_values("SELECT id FROM customers ORDER BY id"), [ 1, 2 ]),
      check.call("emails normalized", conn.select_value("SELECT email FROM customers WHERE id = 1"), "ana@example.test"),
      check.call("subscriptions preserved (ids)", conn.select_values("SELECT id FROM subscriptions ORDER BY id"), [ 1, 2, 3 ]),
      check.call("legacy subscriptions are pending", conn.select_values("SELECT DISTINCT status FROM subscriptions"), [ "pending" ]),
      check.call("plan XOR pack holds", conn.select_value("SELECT count(*) FROM subscriptions WHERE num_nonnulls(subscription_plan_id, pack_id) <> 1"), 0),
      check.call("duplicate extras collapsed", conn.select_value("SELECT count(*) FROM subscription_items WHERE subscription_id = 1 AND kind = 'extra'"), 1),
      check.call("extra included in pack not charged", conn.select_value("SELECT count(*) FROM subscription_items WHERE subscription_id = 2 AND additional_service_id = 1"), 0),
      check.call("price rounded half-up to cents", conn.select_value("SELECT amount_cents FROM price_versions WHERE item_type = 'SubscriptionPlan' AND item_id = 2"), 10000),
      check.call("all migrated items flagged legacy_migration", conn.select_values("SELECT DISTINCT price_source FROM subscription_items"), [ "legacy_migration" ]),
      check.call("reconciliation entries", issues, [
        [ "packs", 1, "duplicate_pack_service_removed" ],
        [ "subscription_plans", 2, "price_rounded_to_cents" ],
        [ "subscriptions", 1, "duplicate_extra_service_collapsed" ],
        [ "subscriptions", 2, "extra_included_in_pack_dropped" ],
        [ "subscriptions", 2, "legacy_total_value_not_reproducible" ],
        [ "subscriptions", 2, "plan_and_pack_both_set_pack_kept" ]
      ])
    ]
    ActiveRecord::Base.establish_connection(base)
    abort "Legacy migration verification FAILED" unless results.all?
    puts "Legacy migration verification passed."
  end
end
