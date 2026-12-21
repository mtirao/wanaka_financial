defmodule PersonalFinancialWeb.EquityController do
  use PersonalFinancialWeb, :controller

  alias PersonalFinancial.Equities.Service
  alias PersonalFinancial.Holdings

  def analyze_default(conn, params) do
    ai? = parse_bool_param(Map.get(params, "ai"))
    owner = conn.assigns.current_user.user_id

    tickers =
      owner
      |> Holdings.list_asset_rows("asset")
      |> Enum.filter(&(&1.category == "equity"))
      |> Enum.map(&(&1.name |> String.trim() |> String.upcase()))
      |> Enum.reject(&(&1 == ""))
      |> Enum.uniq()

    if tickers == [] do
      {:error, 404, "NO_EQUITY_HOLDINGS", "No equity holdings found for your account."}
    else
      case Service.analyze_tickers_for_user(owner, ai?, tickers) do
        {:ok, []} ->
          {:error, 404, "EQUITY_DATA_NOT_FOUND", "No market data returned for your equity holdings."}

        {:ok, list} ->
          json(conn, list)

        {:error, err} ->
          render_equity_error(conn, err)
      end
    end
  end

  def analyze(conn, %{"ticker" => raw_ticker} = params) do
    ai? = parse_bool_param(Map.get(params, "ai"))
    owner = conn.assigns.current_user.user_id

    case Service.normalize_ticker(raw_ticker) do
      {:error, msg} ->
        {:error, 400, "INVALID_TICKER", msg}

      {:ok, ticker} ->
        case Service.analyze_tickers_for_user(owner, ai?, [ticker]) do
          {:ok, [first | _]} ->
            json(conn, first)

          {:ok, []} ->
            {:error, 404, "EQUITY_DATA_NOT_FOUND", "No market data returned for #{ticker}."}

          {:error, err} ->
            render_equity_error(conn, err)
        end
    end
  end

  defp render_equity_error(conn, {:quota_exceeded, retry_after, hourly, daily}) do
    retry = max(1, retry_after)

    conn
    |> put_resp_header("retry-after", Integer.to_string(retry))
    |> put_status(429)
    |> json(%{
      errorCode: "AI_QUOTA_EXCEEDED",
      errorMessage: "You have reached your AI equity insight quota. Please try again later.",
      errorDetails: %{
        retryAfterSeconds: retry,
        hourlyLimit: hourly,
        dailyLimit: daily
      }
    })
  end

  defp render_equity_error(conn, {:market_data_unavailable, retry_after, reason}) do
    conn =
      if is_integer(retry_after) and retry_after > 0 do
        put_resp_header(conn, "retry-after", Integer.to_string(retry_after))
      else
        conn
      end

    conn
    |> put_status(503)
    |> json(%{
      errorCode: "MARKET_DATA_UNAVAILABLE",
      errorMessage: "Market data is temporarily unavailable. Please try again shortly.",
      errorDetails: %{
        retryAfterSeconds: retry_after,
        reason: reason
      }
    })
  end

  defp parse_bool_param(val) when val in [true, "true", "1", "yes"], do: true
  defp parse_bool_param(_), do: false
end
