defmodule PersonalFinancialWeb.Plugs.SecurityHeaders do
  @moduledoc """
  Attaches standard HTTP security headers to every response without clobbering
  headers already set by downstream handlers, matching `SecurityMiddleware.hs`.
  """
  import Plug.Conn

  @csp Enum.join(
         [
           "default-src 'self'",
           "script-src 'self'",
           "style-src 'self' 'unsafe-inline' https://fonts.googleapis.com",
           "font-src 'self' https://fonts.gstatic.com data:",
           "img-src 'self' data: blob:",
           "connect-src 'self' ws: wss:",
           "frame-ancestors 'none'",
           "base-uri 'self'",
           "form-action 'self'",
           "object-src 'none'"
         ],
         "; "
       )

  def init(opts), do: opts

  def call(conn, _opts) do
    hsts? =
      Application.get_env(:personal_financial, :session, [])
      |> Keyword.get(:secure_cookie, false)

    register_before_send(conn, fn conn ->
      base = [
        {"x-content-type-options", "nosniff"},
        {"x-frame-options", "DENY"},
        {"referrer-policy", "strict-origin-when-cross-origin"},
        {"permissions-policy", "geolocation=(self), camera=(), microphone=()"},
        {"content-security-policy", @csp}
      ]

      headers =
        if hsts? do
          base ++ [{"strict-transport-security", "max-age=31536000; includeSubDomains"}]
        else
          base
        end

      Enum.reduce(headers, conn, fn {k, v}, acc ->
        if get_resp_header(acc, k) == [] do
          put_resp_header(acc, k, v)
        else
          acc
        end
      end)
    end)
  end
end
