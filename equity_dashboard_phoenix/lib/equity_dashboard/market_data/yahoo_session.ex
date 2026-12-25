defmodule EquityDashboard.MarketData.YahooSession do
  @moduledoc """
  Maintains a cached Yahoo Finance `{cookie, crumb}` pair for authenticated
  `v10/finance/quoteSummary` calls. Serializes refreshes through a GenServer so
  concurrent LiveView requests never stampede Yahoo's crumb endpoint.
  """

  use GenServer

  @ttl_ms 25 * 60_000
  @user_agent "WanakaEquityIntelligence/1.0"
  @cookie_urls ["https://fc.yahoo.com", "https://finance.yahoo.com/robots.txt"]
  @crumb_hosts ["query1.finance.yahoo.com", "query2.finance.yahoo.com"]

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @doc """
  Returns `{:ok, %{cookie: String.t(), crumb: String.t()}}` or `{:error, reason}`.
  Accepts `req_options` for testing with `Req.Test`.
  """
  def get_credentials(opts \\ []) do
    if Keyword.has_key?(opts, :req_options) do
      fetch_fresh_credentials(opts)
    else
      GenServer.call(__MODULE__, :get_credentials, 15_000)
    end
  end

  def invalidate do
    if Process.whereis(__MODULE__) do
      GenServer.cast(__MODULE__, :invalidate)
    end

    :ok
  end

  def user_agent, do: @user_agent

  # ------------------------------------------------------------------ GenServer

  @impl true
  def init(_opts) do
    {:ok, %{creds: nil, expires_at: 0}}
  end

  @impl true
  def handle_call(:get_credentials, _from, %{creds: creds, expires_at: exp} = state) do
    now = System.monotonic_time(:millisecond)

    if creds != nil and exp > now do
      {:reply, {:ok, creds}, state}
    else
      case fetch_fresh_credentials([]) do
        {:ok, fresh} ->
          {:reply, {:ok, fresh}, %{creds: fresh, expires_at: now + @ttl_ms}}

        {:error, reason} ->
          {:reply, {:error, reason}, %{creds: nil, expires_at: 0}}
      end
    end
  end

  @impl true
  def handle_cast(:invalidate, _state) do
    {:noreply, %{creds: nil, expires_at: 0}}
  end

  # ------------------------------------------------------------------ Fetch flow

  def fetch_fresh_credentials(opts \\ []) do
    req_opts = Keyword.get(opts, :req_options, [])

    with {:ok, cookie} <- fetch_cookie(req_opts),
         {:ok, crumb} <- fetch_crumb(cookie, req_opts) do
      {:ok, %{cookie: cookie, crumb: crumb}}
    end
  end

  defp fetch_cookie(req_opts) do
    Enum.reduce_while(@cookie_urls, {:error, "failed to acquire yahoo session cookie"}, fn url, acc ->
      case Req.get(
             [
               url: url,
               headers: [{"user-agent", @user_agent}, {"accept", "*/*"}],
               redirect: false,
               receive_timeout: 8_000,
               decode_body: false,
               retry: false
             ] ++ req_opts
           ) do
        {:ok, %{headers: headers}} ->
          case extract_cookie_header(headers) do
            nil -> {:cont, acc}
            cookie -> {:halt, {:ok, cookie}}
          end

        {:error, _} ->
          {:cont, acc}
      end
    end)
  end

  defp fetch_crumb(cookie, req_opts) do
    Enum.reduce_while(@crumb_hosts, {:error, "failed to acquire yahoo crumb"}, fn host, acc ->
      url = "https://#{host}/v1/test/getcrumb"

      case Req.get(
             [
               url: url,
               headers: [
                 {"user-agent", @user_agent},
                 {"cookie", cookie},
                 {"accept", "text/plain"}
               ],
               receive_timeout: 8_000,
               decode_body: false,
               retry: false
             ] ++ req_opts
           ) do
        {:ok, %{status: 200, body: body}} when is_binary(body) ->
          trimmed = String.trim(body)

          if trimmed != "" and not String.contains?(trimmed, "<html") do
            {:halt, {:ok, trimmed}}
          else
            {:cont, acc}
          end

        {:ok, %{status: 429}} ->
          {:cont, {:error, "yahoo crumb HTTP 429"}}

        {:ok, %{status: status}} ->
          {:cont, {:error, "yahoo crumb HTTP #{status}"}}

        {:error, _} ->
          {:cont, acc}
      end
    end)
  end

  @doc false
  def extract_cookie_header(headers) when is_map(headers) or is_list(headers) do
    raw_cookies =
      headers
      |> Enum.flat_map(fn
        {k, v} when is_list(v) ->
          if String.downcase(to_string(k)) == "set-cookie", do: v, else: []

        {k, v} when is_binary(v) ->
          if String.downcase(to_string(k)) == "set-cookie", do: [v], else: []

        _ ->
          []
      end)

    pairs =
      raw_cookies
      |> Enum.map(fn line -> line |> String.split(";", parts: 2) |> hd() |> String.trim() end)
      |> Enum.reject(&(&1 == ""))
      |> Enum.uniq()

    case pairs do
      [] -> nil
      list -> Enum.join(list, "; ")
    end
  end

  def extract_cookie_header(_), do: nil
end
