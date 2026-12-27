# frozen_string_literal: true

# Deleting a Redmine user must not fail because of its login audit entries:
# replace a foreign key created without on_delete (installations migrated
# before this fix) by one that sets user_id to NULL. The entries – including
# the login name – are kept.
#
# 旧 redmine_login_audit からの移行ユーザーは user_id に FK がないため、
# fk.nil? の場合も新規に FK を作成する必要がある。
class NullifyLoginAuditsUserOnDelete < ActiveRecord::Migration[7.2]
  def up
    # user_id が bigint の場合、MySQL では型不一致で FK 作成が失敗するため
    # ここではスキップし、004 でカラム型修正と合わせて FK を作成する
    column = columns(:login_audits).find { |c| c.name == 'user_id' }
    if column && column.sql_type =~ /bigint/i
      Rails.logger.info 'LoginAudit: user_id is bigint — deferring FK fix to migration 004'
      return
    end

    fk = foreign_keys(:login_audits).find { |k| k.to_table.to_s == 'users' }

    if fk.nil?
      # FK が存在しない（旧プラグインからの移行 or テーブル直接作成）
      nullify_orphaned_user_ids
      add_foreign_key :login_audits, :users, on_delete: :nullify
    elsif fk.on_delete != :nullify
      # FK はあるが on_delete: :nullify でない（新規インストールの既存環境）
      remove_foreign_key :login_audits, name: fk.name
      add_foreign_key :login_audits, :users, on_delete: :nullify
    end
    # else: 既に on_delete: :nullify なので何もしない
  end

  def down
    # nothing to undo: the stricter key only made user deletion fail
  end

  private

  # 外部キー追加前に、存在しないユーザーを指す user_id を NULL にする。
  # FK がなかった時期（旧 redmine_login_audit からの移行環境など）に削除された
  # ユーザーの行が残っていると、add_foreign_key が既存行の検証で失敗するため。
  # on_delete: :nullify と同じ扱いで、ログイン名などの記録はそのまま残る。
  def nullify_orphaned_user_ids
    execute <<~SQL
      UPDATE login_audits SET user_id = NULL
      WHERE user_id IS NOT NULL
        AND NOT EXISTS (SELECT 1 FROM users WHERE users.id = login_audits.user_id)
    SQL
  end
end
