defmodule PersonalFinancialWeb.Plugs.CsrfOrigin do
  @moduledoc """
  Validates `Origin`, `Referer`, and `Sec-Fetch-Site` on mutating requests
  (`POST`, `PUT`, `PATCH`, `DELETE`), matching `SecurityMiddleware.hs`.

  - Browser requests whose origin matches the effective request origin (honoring
    `X-Forwarded-Host` and `X-Forwarded-Proto`) or an explicitly configured
    allowed origin pass through.
  - Native mobile clients (Swift/Kotlin) and CLI tools (`curl`) do not send
    browser origin headers and pass through.
  - Cross-site browser mutations fail with `403 CSRF_ORIGIN_MISMATCH`.
  """
  import Plug.Conn

  @mutating_methods ~w(POST PUT PATCH DELETE)

  def init(opts), do: opts

  def call(conn, _opts) do
    if conn.method in @mutating_methods do
      if csrf_allowed?(conn) do
        conn
      else
        conn
        |> put_resp_content_type("application/json")
        |> send_resp(
          403,
          Jason.encode!(%{
            errorCode: "CSRF_ORIGIN_MISMATCH",
            errorMessage: "Cross-site request rejected.",
            errorDetails: nil
          })
        )
        |> halt()
      end
    else
      conn
    end
  end

  def csrf_allowed?(conn) do
    hsts? =
      Application.get_env(:personal_financial, :session, [])
      |> Keyword.get(:secure_cookie, false)

    allowed = allowed_origins(hsts?)
    effective = effective_origin(conn, hsts?)

    cond do
      raw_origin = first_header(conn, "origin") ->
        case parse_origin(raw_origin) do
          {:ok, origin} -> origin_matches?(origin, effective, allowed)
          :error -> false
        end

      raw_referer = first_header(conn, "referer") ->
        case parse_origin(raw_referer) do
          {:ok, origin} -> origin_matches?(origin, effective, allowed)
          :error -> false
        end

      fetch_site = first_header(conn, "sec-fetch-site") ->
        String.downcase(String.trim(fetch_site)) != "cross-site"

      true ->
        true
    end
  end

  def parse_origin(raw) when is_binary(raw) do
    trimmed = String.trim(raw)

    if trimmed == "" or String.downcase(trimmed) == "null" do
      :error
    else
      case URI.parse(trimmed) do
        %URI{scheme: scheme, host: host, port: port, userinfo: nil}
        when scheme in ["http", "https"] and is_binary(host) and host != "" ->
          norm_scheme = String.downcase(scheme)
          norm_port = port || default_port(norm_scheme)

          if norm_port in 1..65535 and not String.contains?(host, [" ", "\t", "@"]) do
            {:ok, {norm_scheme, String.downcase(host), norm_port}}
          else
            :error
          end

        _ ->
          :error
      end
    end
  end

  def parse_origin(_), do: :error

  defp effective_origin(conn, default_https?) do
    host_raw =
      first_forwarded(conn, "x-forwarded-host") ||
        first_header(conn, "host") ||
        format_conn_host(conn)

    scheme =
      case first_forwarded(conn, "x-forwarded-proto") do
        nil -> if(default_https?, do: "https", else: to_string(conn.scheme))
        proto ->
          case String.downcase(proto) do
            "https" -> "https"
            "http" -> "http"
            _ -> if(default_https?, do: "https", else: to_string(conn.scheme))
          end
      end

    case host_raw do
      nil -> nil
      h ->
        case parse_origin("#{scheme}://#{h}") do
          {:ok, origin} -> origin
          :error -> nil
        end
    end
  end

  defp format_conn_host(%{host: host, port: port, scheme: scheme}) when is_binary(host) and host != "" do
    default = default_port(to_string(scheme))
    if port && port != default, do: "#{host}:#{port}", else: host
  end

  defp format_conn_host(_), do: nil

  defp allowed_origins(hsts?) do
    configured =
      Application.get_env(:personal_financial, :security, [])
      |> Keyword.get(:allowed_origins, [])

    app_base =
      Application.get_env(:personal_financial, :email, [])
      |> Keyword.get(:app_base_url)

    dev_origins =
      if hsts?, do: [], else: ["http://localhost:5173", "http://127.0.0.1:5173"]

    ([app_base | configured] ++ dev_origins)
    |> Enum.filter(&is_binary/1)
    |> Enum.reduce([], fn raw, acc ->
      case parse_origin(raw) do
        {:ok, origin} -> [origin | acc]
        :error -> acc
      end
    end)
    |> Enum.uniq()
  end

  defp origin_matches?(origin, effective, allowed) do
    origin == effective or origin in allowed
  end

  defp default_port("https"), do: 443
  defp default_port(_), do: 80

  defp first_header(conn, name) do
    case get_req_header(conn, name) do
      [val | _] -> val
      [] -> nil
    end
  end

  defp first_forwarded(conn, name) do
    case first_header(conn, name) do
      nil ->
        nil

      raw ->
        raw
        |> String.split(",", parts: 2)
        |> hd()
        |> String.trim()
        |> case do
          "" -> nil
          val -> val
        end
    end
  end
end
