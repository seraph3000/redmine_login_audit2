# frozen_string_literal: true

# Rails 7.2 の t.references はデフォルトで bigint カラムを作成するが、
# Redmine の users テーブルは integer (4byte) の主キーを使用している。
# MySQL では型不一致の FK 作成がエラーになるため、
# 既存環境で user_id が bigint のまま残っているケースを修正する。
#
# PostgreSQL では bigint→integer の FK は動作するため実害は少ないが、
# 型を揃えておくことでDB間の移植性と一貫性を保つ。
class FixUserIdTypeForMysql < ActiveRecord::Migration[7.2]
  def up
    column = columns(:login_audits).find { |c| c.name == 'user_id' }
    return unless column

    # bigint (8byte) でなければ修正不要
    return unless column.sql_type =~ /bigint/i

    # FK があれば一旦削除（カラム型変更前に必要）
    fk = foreign_keys(:login_audits).find { |k| k.to_table.to_s == 'users' }
    remove_foreign_key :login_audits, name: fk.name if fk

    # bigint → integer に変更
    change_column :login_audits, :user_id, :integer

    # FK を再作成（on_delete: :nullify 付き）
    nullify_orphaned_user_ids
    add_foreign_key :login_audits, :users, on_delete: :nullify
  end

  def down
    # 元に戻す必要は基本的にないが、念のため
    # bigint に戻してもRedmineのusers.idはintegerなので不整合になる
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
