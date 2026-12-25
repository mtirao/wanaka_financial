defmodule EquityDashboardWeb.Endpoint do
  use Phoenix.Endpoint, otp_app: :equity_dashboard

  @session_options [
    store: :cookie,
    key: "_wanaka_equities_lv_key",
    signing_salt: "wanaka_eq_session",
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
    from: :equity_dashboard,
    gzip: not code_reloading?,
    only: EquityDashboardWeb.static_paths()

  plug Plug.Parsers,
    parsers: [:urlencoded, :multipart, :json],
    pass: ["*/*"],
    json_decoder: Phoenix.json_library()

  plug Plug.MethodOverride
  plug Plug.Head
  plug Plug.Session, @session_options
  plug EquityDashboardWeb.Router
end
