# Redmine Login Audit 2

Redmine 6.x/7.0 用のログイン監査プラグインです。

[redmine_login_audit](https://github.com/martin-denizet/redmine_login_audit)（Martin Denizet氏作）を Redmine 6.x / 7.0 向けにリファクタリングしました。

## 機能

- **Webログイン記録** - 成功・失敗を記録
- **API認証記録** - REST APIアクセスを記録
- **SSO対応** - SAML経由のロックユーザー失敗ログも記録
- **管理画面** - フィルタリング、ソート、CSVエクスポート
- **ログパージ** - 古いログの一括削除（誤操作防止付き）

## 動作要件

- Redmine 6.0以上

## インストール

### 新規インストール

```bash
cd /path/to/redmine/plugins
git clone https://github.com/seraph3000/redmine_login_audit2.git
cd /path/to/redmine
bundle exec rake redmine:plugins:migrate RAILS_ENV=production
```

Redmineを再起動してください。

### 旧 redmine_login_audit からの移行

既存データを保持したまま移行できます：

```bash
# 1. 旧プラグイン削除（テーブルは残る）
cd /path/to/redmine
rm -rf plugins/redmine_login_audit

# 2. 新プラグインをインストール
cd plugins
git clone https://github.com/seraph3000/redmine_login_audit2.git

# 3. 状態確認
cd /path/to/redmine
bundle exec rake redmine_login_audit2:check RAILS_ENV=production

# 4. 移行実行
bundle exec rake redmine_login_audit2:migrate_from_v1 RAILS_ENV=production

# 5. 残りのマイグレーションを実行
bundle exec rake redmine:plugins:migrate RAILS_ENV=production

# 6. Redmine再起動（Passenger）
passenger-config restart-app /path/to/redmine

# 7. (任意) 旧マイグレーションレコード削除
bundle exec rake redmine_login_audit2:cleanup_v1 RAILS_ENV=production
```

Passenger以外のアプリケーションサーバー（Puma、Unicornなど）を使っている場合は、手順6を環境に合わせた再起動方法に読み替えてください。

### Rakeタスク一覧


| タスク                                 | 説明                           |
| ---------------------------------------- | -------------------------------- |
| `redmine_login_audit2:check`           | 状態確認                       |
| `redmine_login_audit2:migrate_from_v1` | 旧プラグインから移行           |
| `redmine_login_audit2:cleanup_v1`      | 旧マイグレーションレコード削除 |
| `redmine_login_audit2:stats`           | 統計表示                       |
| `redmine_login_audit2:purge MONTHS=6`  | 古いログ削除                   |

## アンインストール

```bash
cd /path/to/redmine
bundle exec rake redmine:plugins:migrate NAME=redmine_login_audit2 VERSION=0 RAILS_ENV=production
rm -rf plugins/redmine_login_audit2
```

## 設定

「管理」→「プラグイン」→「Redmine Login Audit 2」→「設定」


| 項目              | 説明                                    |
| ------------------- | ----------------------------------------- |
| ログ記録設定      | 記録しない / 成功のみ / 失敗のみ / 両方 |
| API監査           | APIアクセスも記録                       |
| APIキーをフィルタ | URLのAPIキーを[FILTERED]に置換          |
| 1ページの表示件数 | 管理画面の表示件数                      |

## 使い方

「管理」→「ログイン監査」からログを表示。

### フィルタ

Redmine標準のフィルタUIを使用。「フィルタ追加」から条件を選び、演算子（含む・等しい・前方一致・日付範囲など）で自由に組み合わせられる。

- ログインID / IPアドレス / メソッド / URL（テキスト演算子）
- 成功（はい / いいえ）
- ソース（Web / API）
- 作成日（今日・過去N日・範囲などの日付演算子）

現在のフィルタ状態は統計ページにも引き継がれる。

### ログ削除

- 指定月数より古いログを削除（最古ログ日付を表示）
- 全削除（チェックボックス確認必須）

## 対応認証方式


| 方式                    | 成功 | 失敗 | 備考                     |
| ------------------------- | :----: | :----: | -------------------------- |
| Redmine標準ログイン     |  ✓  |  ✓  | 組み込み                 |
| LDAP / Active Directory |  ✓  |  ✓  | 標準の`try_to_login`経由 |
| REST API                |  ✓  |  ✓  | 組み込み                 |
| SAML (redmine_saml)     |  ✓  |  ✓  | 組み込み                 |
| 他のOmniAuth系          |  ✓  |  —  | 失敗は拡張が必要         |

**成功ログ**は Redmine の `controller_account_success_authentication_after` フック経由で全認証方式に対応。

**失敗ログ**は OmniAuth 系プラグインごとにコールバックが異なるため、個別対応が必要。

## 他のOmniAuthプラグインへの拡張

redmine_omniauth_google、redmine_omniauth_azure 等を使っている場合、失敗ログを取得するには `lib/redmine_login_audit2/account_controller_patch.rb` を拡張します。

### 手順1: コールバックメソッド名を確認


| プラグイン              | コールバック               |
| ------------------------- | ---------------------------- |
| redmine_saml            | `login_with_saml_callback` |
| redmine_omniauth_google | `oauth_google_callback`    |
| redmine_omniauth_github | `oauth_github_callback`    |
| redmine_omniauth_azure  | `oauth_azure_callback`     |
| redmine_openid_connect  | `oic_callback`             |

### 手順2: オーバーライドを追加

```ruby
def oauth_google_callback
  auth = request.env['omniauth.auth']

  if auth.present?
    user = User.find_or_create_from_omniauth(auth)

    if user.blank?
      LoginAudit.failure(nil, request, { username: auth[:uid] || auth.info&.email })
    elsif !user.active?
      LoginAudit.failure(user, request, { username: user.login })
    end
  end

  super
end
```

### ポイント

1. **必ず `super` を呼ぶ** - 元のプラグインの処理を実行
2. **`user.active?` をチェック** - SSOはロックユーザーも返すことがある
3. **成功は記録しない** - フックが自動で処理

### 動かない場合

1. コールバックメソッド名を確認: `grep -r "def.*callback" plugins/redmine_omniauth_*`
2. `find_or_create_from_omniauth` の有無を確認（プラグインによって異なる）
3. プラグインの読み込み順序を確認（アルファベット順）

## オリジナルからの変更点

### 削除した機能

- メール通知（SSO環境では不要）
- wice_grid依存（標準ページネーションに変更）

### 技術的変更

- `alias_method_chain` → `prepend`
- `before_filter` → `before_action`
- `attr_accessible` → 削除（Strong Parameters）
- `unloadable` → 削除

### 新機能

- SAML/SSO対応（ロックユーザー失敗ログ）
- CSVストリーミングエクスポート（1,000件ずつバッチ処理）
- パージUI改善（最古ログ日付表示、折りたたみ）
- 全削除保護（チェックボックス確認必須）
- HTML5日付入力（カレンダーヘルパー不要）

## 変更履歴

### v1.0.4 (2026-12-27)

- 外部キーがなかった時期（旧 redmine_login_audit からの移行環境など）に削除されたユーザーの記録が `login_audits` に残っていると、マイグレーション003／004が外部キー制約違反で失敗する問題を修正。外部キーを追加する前に、そうした行の `user_id` をNULLにする。ログイン名などの記録はそのまま残る。
- マイグレーション005を追加。`user_id` を `integer` にし、`users` への外部キー（`on_delete: :nullify`）があることを保証する。004が記録済みなのに外部キーがない環境（004の前に `user_id` を手で変えた場合や、スキーマ変更が取り消されないMySQLで途中失敗した場合など）を修復する

### v1.0.3 (2026-12-08)

- パスワードログイン時に二要素認証とアカウントロックの確認が素通りしていた問題を修正（@hi-ko さん提供、[#2](https://github.com/seraph3000/redmine_login_audit2/pull/2)）
- MySQLで `user_id` の型不一致によりマイグレーションが失敗する問題を修正（[#2](https://github.com/seraph3000/redmine_login_audit2/pull/2)）
- ログイン監査の記録があるとユーザーを削除できない問題を修正。`user_id` をNULLにして記録は残す（[#2](https://github.com/seraph3000/redmine_login_audit2/pull/2)）
- ログイン失敗時にログイン名が記録されない問題を修正（[#2](https://github.com/seraph3000/redmine_login_audit2/pull/2)）
- 旧 redmine_login_audit からの移行時にも `user_id` の外部キーを作成するよう修正
- 既存環境で `user_id` が `bigint` の場合は `integer` に変換
- 統計ページのドイツ語訳を追加（@NetwarHomewood さん提供、[#1](https://github.com/seraph3000/redmine_login_audit2/issues/1)）
- LICENSE・READMEのライセンス表記をMITに戻した（v1.0.2で誤ってGPL v2に戻っていた）

### v1.0.2 (2026-07-12)

- フィルタをRedmineコアのQuery APIへ移行：独自フィルタロジックを廃止し、標準フィルタUI（演算子・フィルタの追加/削除・複数値）に統一
- Redmine 7.0対応。メニュー・凡例アイコンをSVGスプライト（`sprite_icon`）へ移行し、6.x向けフォールバックも用意
- 統計ページを追加：成功/失敗・API/Web比率、日別推移、失敗の多いIP・ログイン上位
- ログインイベントごとのHTTP Referer記録を追加
- 初回表示でper_pageが反映されない不具合を修正
- 全同梱ロケールにフィルタ用ラベル（ソース・日付範囲）を追加

### v1.0.0 (2025-04-10)

- 初回リリース（redmine_login_auditからのリファクタリング）
- Redmine 6.x / Rails 7.2 対応
- Webログイン・APIアクセスの記録
- SAML/SSO失敗ログの記録（redmine_saml対応）
- CSVストリーミングエクスポート（バッチ処理）
- パージUI改善（最古ログ日付表示）
- 全削除保護（チェックボックス確認）
- HTML5日付入力

## ライセンス

MIT License。詳細は [LICENSE](LICENSE) を参照してください。

Martin Denizet 氏の redmine_login_audit（MIT License）をベースにしています。

## クレジット

- オリジナル: Martin Denizet
- リファクタリング: seraph3000