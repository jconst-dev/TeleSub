# Records data that the v1 migrations could not map unambiguously. Rows are
# never deleted silently: every judgment call made during migration lands here.
class CreateReconciliationAndExtensions < ActiveRecord::Migration[8.1]
  def change
    enable_extension "btree_gist"

    create_table :migration_reconciliation_entries do |t|
      t.string :migration_name, null: false
      t.string :entity_type, null: false
      t.bigint :entity_id
      t.string :issue, null: false
      t.jsonb :details, null: false, default: {}
      t.datetime :created_at, null: false, default: -> { "CURRENT_TIMESTAMP" }
    end
    add_index :migration_reconciliation_entries, [ :entity_type, :entity_id ]
  end
end
