defmodule PersonalFinancial.Equities.DailySync do
  @moduledoc """
  Daily automated valuation refresh for user equity holdings.

  Iterates over all `enabled` users' equity assets that have `quantity` (shares)
  set and a valid ticker symbol in `name`, fetches each unique ticker once via
  `PersonalFinancial.Equities.MarketData.fetch_latest_quote/3`, converts
  cross-currency quotes using `PersonalFinancial.Fx`, and records/updates the
  valuation for the latest trading day (`valued_at = quote.as_of`).

  Safety & idempotency invariants:
  - Equity assets without `quantity` are skipped so lump-sum holdings are never
    overwritten with a single-share price.
  - Non-ticker names and unknown symbols are skipped cleanly.
  - Existing manual valuations on `valued_at` are never overwritten.
  - Repeated runs on the same trading day (including weekends/holidays) are
    idempotent no-ops unless the market price changed on an auto-created entry.
  - Calls `Holdings.create_valuation/4` / `Holdings.update_valuation/5`, so
    open Phoenix LiveView sessions update in real time via PubSub.
  """
  import Ecto.Query

  require Logger

  alias PersonalFinancial.Accounts.User
  alias PersonalFinancial.Equities.{MarketData, Service}
  alias PersonalFinancial.Fx.{Cache, Math}
  alias PersonalFinancial.Holdings
  alias PersonalFinancial.Holdings.{Asset, Valuation}
  alias PersonalFinancial.Repo

  @auto_note_prefix "Auto market close"

  def auto_note_prefix, do: @auto_note_prefix

  def sync_all(opts \\ []) do
    today = Keyword.get(opts, :today, Date.utc_today())
    cfg = Keyword.get(opts, :cfg, Service.config())
    quote_fn = Keyword.get(opts, :quote_fn, fn ticker -> MarketData.fetch_latest_quote(ticker, cfg, today) end)
    fx_fn = Keyword.get(opts, :fx_fn, &default_fx_factor/3)
    max_concurrency = Keyword.get(opts, :max_concurrency, 2)

    assets = list_eligible_equity_assets()

    {valid_items, invalid_count} =
      Enum.reduce(assets, {[], 0}, fn asset, {acc, skipped} ->
        case Service.normalize_ticker(asset.name) do
          {:ok, ticker} -> {[{asset, ticker} | acc], skipped}
          {:error, _} -> {acc, skipped + 1}
        end
      end)

    valid_items = Enum.reverse(valid_items)
    unique_tickers = valid_items |> Enum.map(&elem(&1, 1)) |> Enum.uniq()

    quotes_by_ticker =
      unique_tickers
      |> Task.async_stream(
        fn ticker -> {ticker, safe_fetch_quote(quote_fn, ticker)} end,
        max_concurrency: max_concurrency,
        timeout: 15_000,
        on_timeout: :kill_task
      )
      |> Enum.reduce(%{}, fn
        {:ok, {ticker, res}}, acc -> Map.put(acc, ticker, res)
        {:exit, _reason}, acc -> acc
      end)

    counts =
      Enum.reduce(
        valid_items,
        %{updated: 0, unchanged: 0, skipped: invalid_count, failed: 0},
        fn {asset, ticker}, acc ->
          case Map.get(quotes_by_ticker, ticker, {:error, :unavailable, nil, "quote timed out"}) do
            {:ok, quote_map} ->
              apply_quote_to_asset(asset, ticker, quote_map, today, fx_fn, acc)

            {:error, :not_found, _, _} ->
              %{acc | skipped: acc.skipped + 1}

            {:error, :not_found} ->
              %{acc | skipped: acc.skipped + 1}

            {:error, _kind, _retry, reason} ->
              Logger.warning("[EquityDailySync] failed to fetch #{ticker}: #{reason}")
              %{acc | failed: acc.failed + 1}

            {:error, reason} ->
              Logger.warning("[EquityDailySync] failed to fetch #{ticker}: #{inspect(reason)}")
              %{acc | failed: acc.failed + 1}
          end
        end
      )

    {:ok,
     Map.merge(counts, %{
       eligible: length(assets),
       unique_tickers: length(unique_tickers)
     })}
  end

  defp list_eligible_equity_assets do
    from(a in Asset,
      join: u in User,
      on: u.id == a.user_id,
      where:
        u.status == "enabled" and
          a.kind == "asset" and
          a.category == "equity" and
          not is_nil(a.quantity) and
          a.quantity > 0,
      order_by: [asc: a.user_id, asc: a.created_at]
    )
    |> Repo.all()
  end

  defp safe_fetch_quote(quote_fn, ticker) do
    quote_fn.(ticker)
  rescue
    e -> {:error, :unavailable, nil, Exception.message(e)}
  end

  defp apply_quote_to_asset(asset, ticker, quote_map, today, fx_fn, acc) do
    as_of =
      case quote_map[:as_of] do
        %Date{} = d -> if Date.compare(d, today) == :gt, do: today, else: d
        _ -> today
      end

    with {:ok, converted_price, note} <- convert_price_and_note(asset, ticker, quote_map, as_of, fx_fn),
         rounded when rounded > 0 <- Float.round(converted_price * 1.0, 2) do
      upsert_daily_valuation(asset, as_of, rounded, note, today, acc)
    else
      :fx_unavailable ->
        Logger.warning(
          "[EquityDailySync] skipping #{ticker} for asset #{asset.id}: missing FX rate #{quote_map[:currency]} -> #{asset.currency}"
        )

        %{acc | skipped: acc.skipped + 1}

      _ ->
        %{acc | skipped: acc.skipped + 1}
    end
  end

  defp convert_price_and_note(asset, ticker, %{price: raw_price} = quote_map, as_of, fx_fn)
       when is_number(raw_price) and raw_price > 0 do
    quote_curr = quote_map[:currency]

    cond do
      is_nil(quote_curr) or quote_curr == asset.currency ->
        {:ok, raw_price * 1.0, "#{@auto_note_prefix} (#{ticker})"}

      true ->
        case fx_fn.(asset.currency, quote_curr, as_of) do
          {:ok, factor} when is_number(factor) and factor > 0 ->
            raw_str = :erlang.float_to_binary(Float.round(raw_price * 1.0, 2), decimals: 2)
            note = "#{@auto_note_prefix} (#{ticker} · #{raw_str} #{quote_curr} → #{asset.currency})"
            {:ok, raw_price * 1.0 * factor, note}

          _ ->
            :fx_unavailable
        end
    end
  end

  defp convert_price_and_note(_asset, _ticker, _quote_map, _as_of, _fx_fn), do: :invalid_price

  defp upsert_daily_valuation(asset, as_of, rounded, note, today, acc) do
    existing_on_day =
      from(v in Valuation,
        where: v.asset_id == ^asset.id and v.valued_at == ^as_of,
        order_by: [desc: v.created_at]
      )
      |> Repo.all()

    payload = %{
      "value" => rounded,
      "valuedAt" => Date.to_iso8601(as_of),
      "note" => note
    }

    target_dec = Decimal.from_float(rounded)

    case existing_on_day do
      [] ->
        case Holdings.create_valuation(asset.user_id, asset.id, payload, today) do
          {:ok, _} -> %{acc | updated: acc.updated + 1}
          {:error, _} -> %{acc | failed: acc.failed + 1}
          {:error, _, _} -> %{acc | failed: acc.failed + 1}
          {:error, _, _, _} -> %{acc | failed: acc.failed + 1}
        end

      rows ->
        case Enum.find(rows, &auto_valuation?/1) do
          nil ->
            # Respect user's manual valuation on this date
            %{acc | skipped: acc.skipped + 1}

          %Valuation{} = auto_val ->
            if Decimal.compare(auto_val.value, target_dec) == :eq do
              %{acc | unchanged: acc.unchanged + 1}
            else
              case Holdings.update_valuation(asset.user_id, asset.id, auto_val.id, payload, today) do
                {:ok, _} -> %{acc | updated: acc.updated + 1}
                _ -> %{acc | failed: acc.failed + 1}
              end
            end
        end
    end
  end

  defp auto_valuation?(%Valuation{note: note}) when is_binary(note) do
    String.starts_with?(note, @auto_note_prefix)
  end

  defp auto_valuation?(_), do: false

  defp default_fx_factor(asset_currency, quote_currency, as_of) do
    fx_hist = Cache.get_fx_history(asset_currency, [as_of])

    case Math.to_base_on(fx_hist, as_of, quote_currency) || Math.to_base(fx_hist.current_rates, quote_currency) do
      factor when is_number(factor) and factor > 0 -> {:ok, factor}
      _ -> :error
    end
  end
end
