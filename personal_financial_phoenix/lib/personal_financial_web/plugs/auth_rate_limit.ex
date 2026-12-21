defmodule PersonalFinancialWeb.Plugs.AuthRateLimit do
  @moduledoc """
  Per-IP sliding-window rate limiting for public authentication `POST` routes,
  matching `authRateLimitMiddleware` in `RateLimiter.hs`.
  """
  import Plug.Conn

  alias PersonalFinancial.RateLimiter

  def init(opts), do: opts

  def call(conn, _opts) do
    cfg = Application.get_env(:personal_financial, :rate_limit, [])
    enabled? = Keyword.get(cfg, :enabled, true)

    if enabled? and conn.method == "POST" do
      case route_rule(cfg, conn.path_info) do
        nil ->
          conn

        {bucket, rule} ->
          key = "#{bucket}:#{client_ip(conn)}"

          case RateLimiter.check_and_record(key, [rule], 1) do
            {:allowed, _rem} ->
              conn

            {:exceeded, retry_after} ->
              conn
              |> put_resp_header("retry-after", Integer.to_string(retry_after))
              |> put_resp_content_type("application/json")
              |> send_resp(
                429,
                Jason.encode!(%{
                  errorCode: "RATE_LIMITED",
                  errorMessage: "Too many requests. Please try again later.",
                  errorDetails: %{retryAfterSeconds: retry_after}
                })
              )
              |> halt()
          end
      end
    else
      conn
    end
  end

  def client_ip(conn) do
    case get_req_header(conn, "x-forwarded-for") do
      [raw | _] ->
        first = raw |> String.split(",", parts: 2) |> hd() |> String.trim()
        if first != "", do: first, else: format_remote_ip(conn.remote_ip)

      [] ->
        format_remote_ip(conn.remote_ip)
    end
  end

  defp format_remote_ip(ip) when is_tuple(ip) do
    case :inet.ntoa(ip) do
      {:error, _} -> "unknown"
      chars -> List.to_string(chars)
    end
  end

  defp format_remote_ip(_), do: "unknown"

  defp route_rule(cfg, path_info) do
    win = max(1, Keyword.get(cfg, :auth_window_seconds, 900))

    mk = fn bucket, limit ->
      if is_integer(limit) and limit > 0 do
        {bucket, %{max_requests: limit, window_seconds: win}}
      else
        nil
      end
    end

    case path_info do
      ["api", "auth", "login"] -> mk.("auth-login-ip", Keyword.get(cfg, :login_ip_max, 30))
      ["api", "auth", "register"] -> mk.("auth-register-ip", Keyword.get(cfg, :register_ip_max, 10))
      ["api", "auth", "forgot-password"] -> mk.("auth-pwreset-ip", Keyword.get(cfg, :password_reset_ip_max, 5))
      ["api", "auth", "reset-password"] -> mk.("auth-pwreset-ip", Keyword.get(cfg, :password_reset_ip_max, 5))
      ["api", "auth", "verify-email"] -> mk.("auth-verify-ip", Keyword.get(cfg, :verify_email_ip_max, 15))
      _ -> nil
    end
  end
end
