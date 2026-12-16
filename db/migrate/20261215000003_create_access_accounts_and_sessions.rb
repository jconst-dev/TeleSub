class CreateAccessAccountsAndSessions < ActiveRecord::Migration[8.1]
  def change
    create_table :users do |t|
      t.string :name, null: false
      t.string :email, null: false
      t.string :password_digest, null: false
      t.string :role, null: false
      t.references :customer, foreign_key: true, index: { unique: true }
      t.string :status, null: false, default: "active"
      t.datetime :last_login_at
      t.datetime :password_changed_at
      t.timestamps
    end
    add_index :users, "lower(email)", unique: true, name: "index_users_on_lower_email"
    add_check_constraint :users, "role IN ('admin','attendant','customer')", name: "users_role_check"
    add_check_constraint :users, "status IN ('active','disabled')", name: "users_status_check"
    add_check_constraint :users, "(role = 'customer') = (customer_id IS NOT NULL)", name: "users_customer_link_check"

    create_table :sessions do |t|
      t.references :user, null: false, foreign_key: true
      t.string :token_digest, null: false
      t.string :ip_address
      t.string :user_agent
      t.datetime :expires_at, null: false
      t.datetime :last_seen_at, null: false
      t.datetime :revoked_at
      t.timestamps
    end
    add_index :sessions, :token_digest, unique: true
    add_index :sessions, :expires_at
  end
end
