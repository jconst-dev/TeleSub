class CreatePlatformSupportTables < ActiveRecord::Migration[8.1]
  def up
    create_table :app_settings do |t|
      t.integer :invoice_due_days, null: false, default: 5
      t.boolean :auto_suspend_enabled, null: false, default: false
      t.integer :suspension_grace_days, null: false, default: 15
      t.integer :billing_catch_up_limit, null: false, default: 3
      t.references :updated_by, foreign_key: { to_table: :users }
      t.timestamps
    end
    add_check_constraint :app_settings, "id = 1", name: "app_settings_singleton"
    add_check_constraint :app_settings, "invoice_due_days BETWEEN 1 AND 60", name: "app_settings_due_days_range"
    add_check_constraint :app_settings, "suspension_grace_days BETWEEN 0 AND 120", name: "app_settings_grace_range"
    add_check_constraint :app_settings, "billing_catch_up_limit BETWEEN 1 AND 24", name: "app_settings_catch_up_range"
    execute "INSERT INTO app_settings (id, created_at, updated_at) VALUES (1, now(), now())"

    create_table :idempotency_records do |t|
      t.references :user, null: false, foreign_key: true
      t.string :operation, null: false
      t.string :key, null: false
      t.string :request_hash, null: false
      t.string :state, null: false, default: "processing"
      t.integer :response_status
      t.jsonb :response_body
      t.datetime :expires_at, null: false
      t.timestamps
    end
    add_index :idempotency_records, [ :user_id, :operation, :key ], unique: true, name: "index_idempotency_records_scope"
    add_index :idempotency_records, :expires_at
    add_check_constraint :idempotency_records, "state IN ('processing','completed')", name: "idempotency_records_state_check"
    add_check_constraint :idempotency_records, "char_length(key) BETWEEN 8 AND 128", name: "idempotency_records_key_length"

    create_table :audit_events do |t|
      t.references :actor, foreign_key: { to_table: :users }
      t.string :actor_role
      t.string :action, null: false
      t.string :target_type
      t.bigint :target_id
      t.string :request_id
      t.string :ip_address
      t.jsonb :metadata, null: false, default: {}
      t.datetime :created_at, null: false, default: -> { "CURRENT_TIMESTAMP" }
    end
    add_index :audit_events, [ :target_type, :target_id ]
    add_index :audit_events, :created_at
    add_index :audit_events, :action
    execute <<~SQL
      CREATE FUNCTION telesub_audit_events_append_only() RETURNS trigger AS $$
      BEGIN
        RAISE EXCEPTION 'audit_events is append-only' USING ERRCODE = 'check_violation';
      END;
      $$ LANGUAGE plpgsql;
      CREATE TRIGGER audit_events_append_only BEFORE UPDATE OR DELETE ON audit_events
      FOR EACH ROW EXECUTE FUNCTION telesub_audit_events_append_only();
    SQL

    create_table :notifications do |t|
      t.references :customer, null: false, foreign_key: true
      t.string :kind, null: false
      t.string :title, null: false
      t.string :body, null: false
      t.string :dedup_key, null: false
      t.jsonb :data, null: false, default: {}
      t.datetime :read_at
      t.datetime :emailed_at
      t.timestamps
    end
    add_index :notifications, :dedup_key, unique: true
    add_index :notifications, [ :customer_id, :created_at ]
    add_check_constraint :notifications,
      "kind IN ('invoice_issued','invoice_overdue','payment_succeeded','payment_failed','subscription_changed')",
      name: "notifications_kind_check"
  end

  def down
    drop_table :notifications
    execute "DROP TRIGGER IF EXISTS audit_events_append_only ON audit_events"
    execute "DROP FUNCTION IF EXISTS telesub_audit_events_append_only()"
    drop_table :audit_events
    drop_table :idempotency_records
    drop_table :app_settings
  end
end
