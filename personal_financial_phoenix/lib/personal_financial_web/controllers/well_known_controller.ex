defmodule PersonalFinancialWeb.WellKnownController do
  @moduledoc """
  Serves Apple Universal Links (`apple-app-site-association`) and Android App
  Links (`assetlinks.json`) so shared shopping list URLs open directly in the
  installed iOS/macOS or Android app when available.
  """
  use PersonalFinancialWeb, :controller

  @apple_app_id "E5YV4NK229.com.mtirao.PersonalFinancial"
  @android_package "com.mtirao.personalfinancial"

  def apple_app_site_association(conn, _params) do
    app_id = System.get_env("APPLE_APP_ID") || @apple_app_id

    payload = %{
      applinks: %{
        details: [
          %{
            appIDs: [app_id],
            components: [
              %{"/" => "/shared/shopping/*", comment: "Open shared shopping lists in Wanaka"}
            ]
          }
        ]
      }
    }

    conn
    |> put_resp_header("cache-control", "public, max-age=3600")
    |> json(payload)
  end

  def assetlinks(conn, _params) do
    fingerprints =
      (System.get_env("ANDROID_APP_LINK_SHA256") || "")
      |> String.split(",", trim: true)
      |> Enum.map(&String.trim/1)
      |> Enum.reject(&(&1 == ""))

    statements =
      if fingerprints == [] do
        []
      else
        [
          %{
            relation: ["delegate_permission/common.handle_all_urls"],
            target: %{
              namespace: "android_app",
              package_name: @android_package,
              sha256_cert_fingerprints: fingerprints
            }
          }
        ]
      end

    conn
    |> put_resp_header("cache-control", "public, max-age=3600")
    |> json(statements)
  end
end
