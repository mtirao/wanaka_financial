defmodule PersonalFinancial.Email do
  @moduledoc """
  Transactional email builder and delivery adapters (`:log`, `:resend`,
  `:postmark`, and `:test`).
  """
  require Logger

  @type email_payload :: %{
          to: String.t(),
          subject: String.t(),
          text: String.t(),
          html: String.t()
        }

  def config do
    Application.get_env(:personal_financial, :email, [])
  end

  def app_base_url do
    cfg = config()
    (Keyword.get(cfg, :app_base_url) || "http://localhost:4000") |> String.trim_trailing("/")
  end

  # ------------------------------------------------------------------ Builders

  def verification_email(to, token) do
    link = "#{app_base_url()}/verify-email?token=#{URI.encode_www_form(token)}"

    %{
      to: to,
      subject: "Verify your Wanaka Personal Financial email",
      text: """
      Welcome to Wanaka Personal Financial!

      Please verify your email address by opening this link (valid for 24 hours):
      #{link}

      If you did not create this account, you can ignore this email.
      """,
      html: """
      <p>Welcome to <strong>Wanaka Personal Financial</strong>!</p>
      <p>Please verify your email address by clicking the link below (valid for 24 hours):</p>
      <p><a href="#{link}">Verify email address</a></p>
      <p>If you did not create this account, you can ignore this email.</p>
      """
    }
  end

  def password_reset_email(to, token) do
    link = "#{app_base_url()}/reset-password?token=#{URI.encode_www_form(token)}"

    %{
      to: to,
      subject: "Reset your Wanaka Personal Financial password",
      text: """
      We received a request to reset your Wanaka Personal Financial password.

      Open this link to choose a new password (valid for 1 hour):
      #{link}

      If you did not request a password reset, you can safely ignore this email.
      """,
      html: """
      <p>We received a request to reset your <strong>Wanaka Personal Financial</strong> password.</p>
      <p><a href="#{link}">Reset password</a> (valid for 1 hour)</p>
      <p>If you did not request a password reset, you can safely ignore this email.</p>
      """
    }
  end

  def password_changed_email(to) do
    %{
      to: to,
      subject: "Your Wanaka Personal Financial password was changed",
      text: """
      Your Wanaka Personal Financial password was just changed, and all existing sessions were signed out.

      If you did not make this change, reset your password immediately at:
      #{app_base_url()}/forgot-password
      """,
      html: """
      <p>Your <strong>Wanaka Personal Financial</strong> password was just changed, and all existing sessions were signed out.</p>
      <p>If you did not make this change, reset your password immediately at <a href="#{app_base_url()}/forgot-password">#{app_base_url()}/forgot-password</a>.</p>
      """
    }
  end

  def invite_email(to, code, expires_days \\ nil) do
    link = "#{app_base_url()}/register?invite=#{URI.encode_www_form(code)}"
    expiry_note = if expires_days, do: " (expires in #{expires_days} day(s))", else: ""

    %{
      to: to,
      subject: "You're invited to Wanaka Personal Financial",
      text: """
      You have been invited to join Wanaka Personal Financial!

      Invite code: #{code}#{expiry_note}
      Sign up here: #{link}
      """,
      html: """
      <p>You have been invited to join <strong>Wanaka Personal Financial</strong>!</p>
      <p>Invite code: <code>#{code}</code>#{expiry_note}</p>
      <p><a href="#{link}">Create your account</a></p>
      """
    }
  end

  # ------------------------------------------------------------------ Delivery

  @spec deliver(email_payload()) :: :ok | {:error, term()}
  def deliver(%{to: to, subject: subject, text: text, html: html} = payload) do
    cfg = config()
    provider = Keyword.get(cfg, :provider, :log)
    from = Keyword.get(cfg, :from, "Wanaka Personal Financial <no-reply@localhost>")
    timeout_ms = Keyword.get(cfg, :timeout_seconds, 10) * 1_000

    case provider do
      :test ->
        send(self(), {:email_delivered, payload})
        :ok

      :log ->
        Logger.info("[email:log] to=#{to} subject=#{inspect(subject)}\n#{text}")
        :ok

      :resend ->
        deliver_resend(Keyword.get(cfg, :resend_api_key), from, to, subject, text, html, timeout_ms)

      :postmark ->
        deliver_postmark(Keyword.get(cfg, :postmark_server_token), from, to, subject, text, html, timeout_ms)
    end
  end

  defp deliver_resend(nil, _from, to, subject, _text, _html, _timeout_ms) do
    Logger.warning("[email:resend] RESEND_API_KEY missing; skipping send to=#{to} subject=#{inspect(subject)}")
    {:error, :missing_api_key}
  end

  defp deliver_resend(api_key, from, to, subject, text, html, timeout_ms) do
    case Req.post("https://api.resend.com/emails",
           headers: [{"authorization", "Bearer #{api_key}"}],
           json: %{from: from, to: [to], subject: subject, text: text, html: html},
           receive_timeout: timeout_ms
         ) do
      {:ok, %{status: status}} when status in 200..299 -> :ok
      {:ok, %{status: status, body: body}} -> {:error, {:http_error, status, body}}
      {:error, reason} -> {:error, reason}
    end
  end

  defp deliver_postmark(nil, _from, to, subject, _text, _html, _timeout_ms) do
    Logger.warning("[email:postmark] POSTMARK_SERVER_TOKEN missing; skipping send to=#{to} subject=#{inspect(subject)}")
    {:error, :missing_api_key}
  end

  defp deliver_postmark(token, from, to, subject, text, html, timeout_ms) do
    case Req.post("https://api.postmarkapp.com/email",
           headers: [{"x-postmark-server-token", token}],
           json: %{"From" => from, "To" => to, "Subject" => subject, "TextBody" => text, "HtmlBody" => html},
           receive_timeout: timeout_ms
         ) do
      {:ok, %{status: status}} when status in 200..299 -> :ok
      {:ok, %{status: status, body: body}} -> {:error, {:http_error, status, body}}
      {:error, reason} -> {:error, reason}
    end
  end
end
