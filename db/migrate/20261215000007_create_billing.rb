class CreateBilling < ActiveRecord::Migration[8.1]
  def up
    create_table :subscription_changes do |t|
      t.references :subscription, null: false, foreign_key: true
      t.string :action, null: false
      t.string :status, null: false, default: "applied"
      t.date :effective_on, null: false
      t.jsonb :payload, null: false, default: {}
      t.string :reason
      t.references :actor, foreign_key: { to_table: :users }
      t.datetime :applied_at
      t.timestamps
    end
    add_check_constraint :subscription_changes,
      "action IN ('create','activate','change','suspend','reactivate','cancel','schedule_change','schedule_cancel','discard_scheduled','migrate')",
      name: "subscription_changes_action_check"
    add_check_constraint :subscription_changes, "status IN ('applied','scheduled','discarded')", name: "subscription_changes_status_check"
    add_index :subscription_changes, :subscription_id, unique: true, where: "status = 'scheduled'",
      name: "index_subscription_changes_one_scheduled"
    add_index :subscription_changes, :effective_on, where: "status = 'scheduled'", name: "index_subscription_changes_due"

    create_table :invoices do |t|
      t.string :number, null: false
      t.string :kind, null: false, default: "recurring"
      t.references :customer, null: false, foreign_key: true
      t.references :subscription, null: false, foreign_key: true
      t.integer :period_index
      t.date :period_start, null: false
      t.date :period_end, null: false
      t.date :issued_on, null: false
      t.date :due_on, null: false
      t.string :status, null: false, default: "draft"
      t.bigint :subtotal_cents, null: false, default: 0
      t.bigint :discount_cents, null: false, default: 0
      t.bigint :adjustments_cents, null: false, default: 0
      t.bigint :total_cents, null: false, default: 0
      t.string :currency, null: false, default: "BRL"
      t.datetime :paid_at
      t.datetime :voided_at
      t.string :void_reason
      t.references :voided_by, foreign_key: { to_table: :users }
      t.timestamps
    end
    add_index :invoices, :number, unique: true
    add_index :invoices, [ :subscription_id, :period_start ], unique: true, where: "kind = 'recurring'",
      name: "index_invoices_one_per_cycle"
    add_index :invoices, :subscription_id, unique: true, where: "kind = 'final'", name: "index_invoices_one_final"
    add_index :invoices, [ :status, :due_on ]
    add_index :invoices, :issued_on
    add_check_constraint :invoices, "kind IN ('recurring','final')", name: "invoices_kind_check"
    add_check_constraint :invoices, "status IN ('draft','open','paid','void')", name: "invoices_status_check"
    add_check_constraint :invoices, "currency = 'BRL'", name: "invoices_currency_check"
    add_check_constraint :invoices, "period_end > period_start AND due_on >= issued_on", name: "invoices_dates_check"
    add_check_constraint :invoices, "subtotal_cents >= 0 AND discount_cents >= 0 AND discount_cents <= subtotal_cents AND total_cents >= 0",
      name: "invoices_amounts_check"
    add_check_constraint :invoices, "total_cents = subtotal_cents - discount_cents + adjustments_cents", name: "invoices_total_check"
    add_check_constraint :invoices, "(status = 'paid') = (paid_at IS NOT NULL)", name: "invoices_paid_at_check"
    add_check_constraint :invoices, "(status = 'void') = (voided_at IS NOT NULL)", name: "invoices_voided_at_check"
    add_check_constraint :invoices, "kind <> 'recurring' OR period_index IS NOT NULL", name: "invoices_period_index_check"
    execute "CREATE SEQUENCE invoice_number_seq START 1"

    create_table :invoice_items do |t|
      t.references :invoice, null: false, foreign_key: true
      t.string :kind, null: false
      t.string :description, null: false
      t.bigint :amount_cents, null: false
      t.integer :position, null: false
      t.references :subscription_item, foreign_key: true
      t.references :discount, foreign_key: true
      t.timestamps
    end
    add_check_constraint :invoice_items, "kind IN ('recurring','discount','adjustment')", name: "invoice_items_kind_check"
    add_check_constraint :invoice_items,
      "(kind = 'recurring' AND amount_cents >= 0) OR (kind = 'discount' AND amount_cents <= 0) OR kind = 'adjustment'",
      name: "invoice_items_sign_check"
    add_index :invoice_items, [ :invoice_id, :position ], unique: true

    create_table :subscription_adjustments do |t|
      t.references :subscription, null: false, foreign_key: true
      t.references :subscription_change, foreign_key: true
      t.references :invoice, foreign_key: true
      t.references :invoice_item, foreign_key: true
      t.string :kind, null: false
      t.string :description, null: false
      t.bigint :amount_cents, null: false
      t.date :effective_on, null: false
      t.timestamps
    end
    add_check_constraint :subscription_adjustments, "kind IN ('proration_charge','proration_credit','credit_carryover')",
      name: "subscription_adjustments_kind_check"
    add_check_constraint :subscription_adjustments,
      "(kind = 'proration_charge' AND amount_cents > 0) OR (kind IN ('proration_credit','credit_carryover') AND amount_cents < 0)",
      name: "subscription_adjustments_sign_check"
    add_index :subscription_adjustments, :subscription_id, where: "invoice_id IS NULL", name: "index_subscription_adjustments_unbilled"

    create_table :payments do |t|
      t.references :invoice, null: false, foreign_key: true
      t.string :status, null: false
      t.bigint :amount_cents, null: false
      t.string :currency, null: false, default: "BRL"
      t.string :reference, null: false
      t.string :failure_reason
      t.datetime :processed_at
      t.references :actor, foreign_key: { to_table: :users }
      t.timestamps
    end
    add_index :payments, :reference, unique: true
    add_index :payments, :invoice_id, unique: true, where: "status = 'succeeded'", name: "index_payments_one_success_per_invoice"
    add_index :payments, :invoice_id, unique: true, where: "status = 'pending'", name: "index_payments_one_pending_per_invoice"
    add_index :payments, :processed_at
    add_check_constraint :payments, "status IN ('pending','succeeded','failed')", name: "payments_status_check"
    add_check_constraint :payments, "amount_cents > 0", name: "payments_amount_check"
    add_check_constraint :payments, "currency = 'BRL'", name: "payments_currency_check"
    add_check_constraint :payments, "(status = 'pending') = (processed_at IS NULL)", name: "payments_processed_at_check"

    # Issued invoices and their lines are immutable at the database level.
    # Allowed transitions on an issued invoice only touch status/void/paid fields.
    execute <<~SQL
      CREATE FUNCTION telesub_invoices_guard() RETURNS trigger AS $$
      BEGIN
        IF TG_OP = 'DELETE' THEN
          RAISE EXCEPTION 'invoices cannot be deleted (invoice %)', OLD.id USING ERRCODE = 'check_violation';
        END IF;
        IF OLD.status <> 'draft' AND (
             NEW.subtotal_cents <> OLD.subtotal_cents OR NEW.discount_cents <> OLD.discount_cents
          OR NEW.adjustments_cents <> OLD.adjustments_cents OR NEW.total_cents <> OLD.total_cents
          OR NEW.number <> OLD.number OR NEW.period_start <> OLD.period_start OR NEW.period_end <> OLD.period_end
          OR NEW.customer_id <> OLD.customer_id OR NEW.subscription_id <> OLD.subscription_id
          OR NEW.issued_on <> OLD.issued_on OR NEW.due_on <> OLD.due_on) THEN
          RAISE EXCEPTION 'issued invoice % is immutable', OLD.id USING ERRCODE = 'check_violation';
        END IF;
        IF OLD.status IN ('paid','void') AND NEW.status <> OLD.status THEN
          RAISE EXCEPTION 'invoice % is final (%)', OLD.id, OLD.status USING ERRCODE = 'check_violation';
        END IF;
        RETURN NEW;
      END;
      $$ LANGUAGE plpgsql;
      CREATE TRIGGER invoices_guard BEFORE UPDATE OR DELETE ON invoices
      FOR EACH ROW EXECUTE FUNCTION telesub_invoices_guard();

      CREATE FUNCTION telesub_invoice_items_guard() RETURNS trigger AS $$
      DECLARE inv_status text;
      BEGIN
        SELECT status INTO inv_status FROM invoices WHERE id = COALESCE(NEW.invoice_id, OLD.invoice_id);
        IF inv_status IS DISTINCT FROM 'draft' THEN
          RAISE EXCEPTION 'lines of issued invoice cannot change' USING ERRCODE = 'check_violation';
        END IF;
        RETURN COALESCE(NEW, OLD);
      END;
      $$ LANGUAGE plpgsql;
      CREATE TRIGGER invoice_items_guard BEFORE INSERT OR UPDATE OR DELETE ON invoice_items
      FOR EACH ROW EXECUTE FUNCTION telesub_invoice_items_guard();
    SQL
  end

  def down
    execute "DROP TRIGGER IF EXISTS invoice_items_guard ON invoice_items"
    execute "DROP TRIGGER IF EXISTS invoices_guard ON invoices"
    execute "DROP FUNCTION IF EXISTS telesub_invoice_items_guard()"
    execute "DROP FUNCTION IF EXISTS telesub_invoices_guard()"
    drop_table :payments
    drop_table :subscription_adjustments
    drop_table :invoice_items
    drop_table :invoices
    execute "DROP SEQUENCE IF EXISTS invoice_number_seq"
    drop_table :subscription_changes
  end
end
