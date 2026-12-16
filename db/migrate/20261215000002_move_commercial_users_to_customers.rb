# The original `users` table holds commercial customers, not login accounts.
# It is renamed to `customers` (IDs preserved) and `users` is recreated later
# for access accounts. Rows that cannot satisfy the new constraints abort the
# migration with a report instead of being altered or deleted silently.
class MoveCommercialUsersToCustomers < ActiveRecord::Migration[8.1]
  def up
    preflight!

    rename_table :users, :customers

    execute "UPDATE customers SET email = lower(btrim(email)), name = btrim(name)"

    change_column_null :customers, :name, false
    change_column_null :customers, :email, false
    add_column :customers, :birth_date, :date
    add_column :customers, :status, :string, null: false, default: "active"
    add_column :customers, :archived_at, :datetime
    add_column :customers, :lock_version, :integer, null: false, default: 0

    add_index :customers, "lower(email)", unique: true, name: "index_customers_on_lower_email"
    add_index :customers, "lower(name) text_pattern_ops", name: "index_customers_on_lower_name"
    add_index :customers, :status

    add_check_constraint :customers, "status IN ('active','inactive')", name: "customers_status_check"
    add_check_constraint :customers, "age IS NULL OR (age >= 18 AND age <= 130)", name: "customers_age_check"
    add_check_constraint :customers, "age IS NOT NULL OR birth_date IS NOT NULL", name: "customers_age_or_birth_date"
    add_check_constraint :customers, "char_length(name) BETWEEN 2 AND 120", name: "customers_name_length"
    add_check_constraint :customers, "char_length(email) <= 254 AND email LIKE '%_@_%'", name: "customers_email_format"
  end

  def down
    remove_check_constraint :customers, name: "customers_email_format"
    remove_check_constraint :customers, name: "customers_name_length"
    remove_check_constraint :customers, name: "customers_age_or_birth_date"
    remove_check_constraint :customers, name: "customers_age_check"
    remove_check_constraint :customers, name: "customers_status_check"
    remove_index :customers, name: "index_customers_on_lower_name"
    remove_index :customers, name: "index_customers_on_lower_email"
    remove_index :customers, :status
    remove_column :customers, :lock_version
    remove_column :customers, :archived_at
    remove_column :customers, :status
    remove_column :customers, :birth_date
    change_column_null :customers, :email, true
    change_column_null :customers, :name, true
    rename_table :customers, :users
  end

  private

  def preflight!
    problems = select_all(<<~SQL).to_a
      SELECT id, 'missing_name' AS issue FROM users WHERE name IS NULL OR btrim(name) = ''
      UNION ALL SELECT id, 'missing_email' FROM users WHERE email IS NULL OR btrim(email) = ''
      UNION ALL SELECT id, 'missing_age' FROM users WHERE age IS NULL
      UNION ALL SELECT id, 'underage_or_invalid_age' FROM users WHERE age < 18 OR age > 130
      UNION ALL SELECT u.id, 'duplicate_normalized_email' FROM users u
        WHERE EXISTS (SELECT 1 FROM users o WHERE o.id <> u.id AND lower(btrim(o.email)) = lower(btrim(u.email)))
    SQL
    return if problems.empty?

    # The migration transaction rolls back on failure, so the report travels in
    # the error message rather than in migration_reconciliation_entries.
    raise ActiveRecord::MigrationError,
      "#{problems.size} legacy user rows violate v1 customer rules: #{problems.map { |r| "#{r['id']}:#{r['issue']}" }.join(', ')}. " \
      "Fix them manually (see docs/migration.md) and rerun. Nothing was changed."
  end
end
