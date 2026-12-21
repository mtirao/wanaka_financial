import Config

config :personal_financial, PersonalFinancialWeb.Endpoint,
  cache_static_manifest: "priv/static/cache_manifest.json"

config :logger, level: :info
