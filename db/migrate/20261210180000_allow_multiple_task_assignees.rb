class AllowMultipleTaskAssignees < ActiveRecord::Migration[8.1]
  def up
    add_column :tasks, :assignee_emails, :string, array: true, default: [], null: false
    execute "UPDATE tasks SET assignee_emails = ARRAY[assignee_email]"
    add_index :tasks, :assignee_emails, using: :gin
    remove_column :tasks, :assignee_email
  end

  def down
    if select_value("SELECT EXISTS (SELECT 1 FROM tasks WHERE cardinality(assignee_emails) <> 1)")
      raise ActiveRecord::IrreversibleMigration, "Some tasks do not have exactly one assignee"
    end

    add_column :tasks, :assignee_email, :string
    execute "UPDATE tasks SET assignee_email = assignee_emails[1]"
    change_column_null :tasks, :assignee_email, false
    add_index :tasks, [ :assignee_email, :status, :due_on ]
    remove_column :tasks, :assignee_emails
  end
end
