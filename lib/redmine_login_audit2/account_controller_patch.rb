# frozen_string_literal: true

module RedmineLoginAudit2
  module AccountControllerPatch
    # SAMLコールバック用のオーバーライド（redmine_samlプラグイン対応）
    # ロックされたユーザーがSSO経由でログインしようとした場合の失敗を記録
    def login_with_saml_callback
      # redmine_samlがインストールされていない場合はスキップ
      unless RedmineLoginAudit2.saml_plugin_installed?
        return super if defined?(super)
        return render_404
      end

      begin
        auth = request.env['omniauth.auth']
        if auth.present?
          # redmine_samlと同じ方法でユーザーを取得
          user = User.find_or_create_from_omniauth(auth)
          if user.blank?
            # ユーザーが見つからない/作成できない
            LoginAudit.failure(nil, request, { username: auth[:uid] })
          elsif !user.active?
            # ユーザーは存在するがロック/無効化されている
            LoginAudit.failure(user, request, { username: user.login })
          end
        end
      rescue => e
          Rails.logger.error "LoginAudit: Error in SAML callback: #{e.message}"
      end
      # 元のメソッド（redmine_samlのlogin_with_saml_callback）を呼び出す
      super
    end

    # SAML認証失敗時のコールバック
    def login_with_saml_failure
      # redmine_samlがインストールされていない場合はスキップ
      unless RedmineLoginAudit2.saml_plugin_installed?
        return super if defined?(super)
        return render_404
      end

      LoginAudit.failure(nil, request, { username: params[:message] || 'saml_failure' })
      super
    end

    private

    # Redmine declares both private: keep them private (public methods of a
    # controller are actions).
    # Failed password login (unknown login or wrong password). Redmine calls
    # this itself from password_authentication, so its login flow – including
    # two-factor authentication and the checks for locked/inactive accounts –
    # stays untouched. (An earlier version replaced password_authentication
    # with a copy that called successful_authentication directly: users with
    # 2FA enabled were logged in without the second factor, and locked users
    # got a session started.)
    def invalid_credentials
      LoginAudit.failure(nil, request, params)
      super
    end

    # Correct password, but the account is locked or not activated yet.
    # Only for the password login – the SAML callback above records its own.
    def handle_inactive_user(user, *args)
      LoginAudit.failure(user, request, { username: user.login }) if action_name == 'login'
      super
    end
  end
end
