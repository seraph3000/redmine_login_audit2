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
    add_foreign_key :login_audits, :users, on_delete: :nullify
  end

  def down
    # 元に戻す必要は基本的にないが、念のため
    # bigint に戻してもRedmineのusers.idはintegerなので不整合になる
  end
end