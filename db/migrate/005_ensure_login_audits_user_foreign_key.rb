# frozen_string_literal: true

# login_audits.user_id を最終的に必ず
#   「integer 型 ＋ users への外部キー（on_delete: :nullify）」
# の状態にそろえる。何度実行しても結果は同じ。
#
# 003/004 はその時点の状態を見て処理を飛ばすことがあるため、
# 次のような環境では 004 が記録済みでも外部キーが付いていないことがある。
#   - 004 の実行前に user_id を手作業で integer に変えた
#   - MySQL で 004 が途中で失敗した（DDL はトランザクションで戻らない）
# 004 は記録済みだと再実行されないので、修復は新しいマイグレーションで行う。
class EnsureLoginAuditsUserForeignKey < ActiveRecord::Migration[7.2]
  def up
    column = columns(:login_audits).find { |c| c.name == 'user_id' }
    return unless column

    if column.sql_type =~ /bigint/i
      # カラム型を変える前に既存の FK を外す
      fk = users_foreign_key
      remove_foreign_key :login_audits, name: fk.name if fk
      change_column :login_audits, :user_id, :integer
    end

    fk = users_foreign_key
    return if fk && fk.on_delete == :nullify

    remove_foreign_key :login_audits, name: fk.name if fk
    nullify_orphaned_user_ids
    add_foreign_key :login_audits, :users, on_delete: :nullify
  end

  def down
    # nothing to undo
  end

  private

  def users_foreign_key
    foreign_keys(:login_audits).find { |k| k.to_table.to_s == 'users' }
  end

  # 外部キー追加前に、存在しないユーザーを指す user_id を NULL にする。
  # ログイン名などの記録はそのまま残る（on_delete: :nullify と同じ扱い）。
  def nullify_orphaned_user_ids
    execute <<~SQL
      UPDATE login_audits SET user_id = NULL
      WHERE user_id IS NOT NULL
        AND NOT EXISTS (SELECT 1 FROM users WHERE users.id = login_audits.user_id)
    SQL
  end
end
