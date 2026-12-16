class CreateDiscounts < ActiveRecord::Migration[8.1]
  def change
    create_table :discounts do |t|
      t.string :code, null: false
      t.string :name, null: false
      t.string :kind, null: false
      t.integer :percent_bp
      t.integer :amount_cents
      t.string :scope_type, null: false, default: "all"
      t.bigint :scope_id
      t.date :starts_on, null: false
      t.date :ends_on
      t.string :status, null: false, default: "active"
      t.references :created_by, foreign_key: { to_table: :users }
      t.timestamps
    end
    add_index :discounts, "lower(code)", unique: true, name: "index_discounts_on_lower_code"
    add_check_constraint :discounts, "kind IN ('percent','fixed')", name: "discounts_kind_check"
    add_check_constraint :discounts,
      "(kind = 'percent' AND percent_bp BETWEEN 1 AND 10000 AND amount_cents IS NULL) OR " \
      "(kind = 'fixed' AND amount_cents BETWEEN 1 AND 10000000 AND percent_bp IS NULL)",
      name: "discounts_value_check"
    add_check_constraint :discounts, "scope_type IN ('all','SubscriptionPlan','Pack','AdditionalService')", name: "discounts_scope_type_check"
    add_check_constraint :discounts, "(scope_type = 'all') = (scope_id IS NULL)", name: "discounts_scope_id_check"
    add_check_constraint :discounts, "ends_on IS NULL OR ends_on > starts_on", name: "discounts_interval_check"
    add_check_constraint :discounts, "status IN ('active','archived')", name: "discounts_status_check"
    add_check_constraint :discounts, "code ~ '^[A-Za-z0-9_-]{3,40}$'", name: "discounts_code_format"
  end
end
