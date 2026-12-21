defmodule PersonalFinancialWeb.Endpoint do
  use Phoenix.Endpoint, otp_app: :personal_financial

  @session_options [
    store: :cookie,
    key: "_personal_financial_lv_key",
    signing_salt: "wanaka_lv_session",
    same_site: "Lax"
  ]

  socket "/live", Phoenix.LiveView.Socket,
    websocket: [connect_info: [session: @session_options]],
    longpoll: false

  if code_reloading? do
    plug Phoenix.CodeReloader
  end

  plug Plug.RequestId
  plug Plug.Telemetry, event_prefix: [:phoenix, :endpoint]

  plug Plug.Static,
    at: "/",
    from: :personal_financial,
    gzip: not code_reloading?,
    only: PersonalFinancialWeb.static_paths()

  plug PersonalFinancialWeb.Plugs.SecurityHeaders
  plug PersonalFinancialWeb.Plugs.CsrfOrigin
  plug PersonalFinancialWeb.Plugs.AuthRateLimit
  plug :default_api_json_format

  plug Plug.Parsers,
    parsers: [:urlencoded, :multipart, :json],
    pass: ["*/*"],
    json_decoder: Phoenix.json_library()

  plug Plug.MethodOverride
  plug Plug.Head
  plug Plug.Session, @session_options
  plug PersonalFinancialWeb.Router

  defp default_api_json_format(%{path_info: ["api" | _]} = conn, _opts) do
    Phoenix.Controller.put_format(conn, "json")
  end

  defp default_api_json_format(conn, _opts), do: conn
end
