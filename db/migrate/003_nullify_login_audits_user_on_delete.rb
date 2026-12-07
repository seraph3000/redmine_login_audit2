# frozen_string_literal: true

# Deleting a Redmine user must not fail because of its login audit entries:
# replace a foreign key created without on_delete (installations migrated
# before this fix) by one that sets user_id to NULL. The entries – including
# the login name – are kept.
class NullifyLoginAuditsUserOnDelete < ActiveRecord::Migration[7.2]
  def up
    fk = foreign_keys(:login_audits).find { |k| k.to_table.to_s == 'users' }
    return if fk.nil? || fk.on_delete == :nullify

    remove_foreign_key :login_audits, name: fk.name
    add_foreign_key :login_audits, :users, on_delete: :nullify
  end

  def down
    # nothing to undo: the stricter key only made user deletion fail
  end
end
