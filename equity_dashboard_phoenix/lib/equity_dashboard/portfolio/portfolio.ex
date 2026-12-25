defmodule EquityDashboard.Portfolio do
  @moduledoc """
  Equity holdings, valuations, Buy/Sell execution, cost-basis / P&L math, and
  Investor Profile allocation comparison — reading and writing the shared
  Wanaka `assets` and `valuations` tables plus the `equity_trades` journal.
  """
  import Ecto.Query

  alias EquityDashboard.{Events, Fx, InvestorProfiles, Preferences, Repo, Validation}
  alias EquityDashboard.Portfolio.{Asset, EquityTrade, Valuation}
  alias EquityDashboard.Research

  @doc """
  Lists all user-owned equity positions enriched with latest valuation,
  average cost basis & unrealized P&L (from `equity_trades`), base-currency
  value, portfolio weight, and latest AI research report badge.
  """
  def list_equity_positions(user_id) when is_binary(user_id) do
    base_currency = Preferences.get_preferences(user_id).base_currency
    rates = Fx.latest_rates().rates

    equities =
      Repo.all(
        from a in Asset,
          where: a.user_id == ^user_id and a.kind == "asset" and a.category == "equity",
          order_by: [asc: fragment("upper(?)", a.name)]
      )

    latest_vals = latest_valuations_by_asset_ids(Enum.map(equities, & &1.id))
    trades_by_ticker = trades_grouped_by_ticker(user_id)
    latest_reports = Research.latest_reports_by_ticker(user_id)

    raw_positions =
      Enum.map(equities, fn asset ->
        ticker = asset.name |> String.trim() |> String.upcase()
        val = Map.get(latest_vals, asset.id)
        unit_price = if val, do: Decimal.to_float(val.value), else: 0.0
        qty = if asset.quantity, do: Decimal.to_float(asset.quantity), else: nil

        position_value =
          if is_number(qty) and qty > 0 do
            Float.round(unit_price * qty, 2)
          else
            Float.round(unit_price, 2)
          end

        position_base = Fx.convert(position_value, asset.currency, base_currency, rates)
        ticker_trades = Map.get(trades_by_ticker, ticker, [])
        cost_stats = compute_cost_stats(ticker_trades, qty, unit_price)
        report = Map.get(latest_reports, ticker)

        %{
          asset_id: asset.id,
          ticker: ticker,
          name: asset.name,
          currency: asset.currency,
          quantity: qty,
          unit_price: unit_price,
          valued_at: val && val.valued_at,
          valuation_note: val && val.note,
          position_value: position_value,
          position_base: position_base,
          base_currency: base_currency,
          avg_cost: cost_stats.avg_cost,
          cost_basis: cost_stats.cost_basis,
          unrealized_pnl: cost_stats.unrealized_pnl,
          unrealized_pnl_pct: cost_stats.unrealized_pnl_pct,
          realized_pnl: cost_stats.realized_pnl,
          trade_count: length(ticker_trades),
          notes: asset.notes,
          latest_report: report
        }
      end)

    total_equity_base =
      raw_positions
      |> Enum.reduce(0.0, fn p, acc -> acc + p.position_base end)
      |> Float.round(2)

    raw_positions
    |> Enum.map(fn p ->
      weight_pct =
        if total_equity_base > 0 do
          Float.round(p.position_base / total_equity_base * 100.0, 1)
        else
          0.0
        end

      Map.put(p, :weight_pct, weight_pct)
    end)
    |> Enum.sort_by(& &1.position_base, :desc)
  end

  @doc """
  Computes high-level dashboard metrics including actual equity allocation %
  of total Wanaka gross assets compared to the user's Investor Profile target.
  """
  def portfolio_summary(user_id) when is_binary(user_id) do
    base_currency = Preferences.get_preferences(user_id).base_currency
    rates = Fx.latest_rates().rates
    positions = list_equity_positions(user_id)

    total_equity_base =
      positions
      |> Enum.reduce(0.0, &(&1.position_base + &2))
      |> Float.round(2)

    all_assets =
      Repo.all(from a in Asset, where: a.user_id == ^user_id and a.kind == "asset")

    all_vals = latest_valuations_by_asset_ids(Enum.map(all_assets, & &1.id))

    total_assets_base =
      all_assets
      |> Enum.reduce(0.0, fn a, acc ->
        v = Map.get(all_vals, a.id)
        unit = if v, do: Decimal.to_float(v.value), else: 0.0
        qty = if a.category == "equity" and a.quantity, do: Decimal.to_float(a.quantity), else: nil
        native = if qty, do: unit * qty, else: unit
        acc + Fx.convert(native, a.currency, base_currency, rates)
      end)
      |> Float.round(2)

    actual_equity_pct =
      if total_assets_base > 0 do
        Float.round(total_equity_base / total_assets_base * 100.0, 1)
      else
        0.0
      end

    investor_profile = InvestorProfiles.get_profile(user_id)
    target_equity_pct = investor_profile && investor_profile.equities_pct

    allocation_gap_pct =
      if is_integer(target_equity_pct) do
        Float.round(actual_equity_pct - target_equity_pct * 1.0, 1)
      else
        nil
      end

    {total_cost_base, total_unrealized_base, has_cost_basis?} =
      Enum.reduce(positions, {0.0, 0.0, false}, fn p, {c_acc, u_acc, any?} ->
        if is_number(p.cost_basis) and is_number(p.unrealized_pnl) do
          c_base = Fx.convert(p.cost_basis, p.currency, base_currency, rates)
          u_base = Fx.convert(p.unrealized_pnl, p.currency, base_currency, rates)
          {c_acc + c_base, u_acc + u_base, true}
        else
          {c_acc, u_acc, any?}
        end
      end)

    unrealized_pnl_pct =
      if has_cost_basis? and total_cost_base > 0 do
        Float.round(total_unrealized_base / total_cost_base * 100.0, 2)
      else
        nil
      end

    concentrated = Enum.filter(positions, &(&1.weight_pct > 25.0))

    %{
      base_currency: base_currency,
      positions: positions,
      holding_count: length(positions),
      total_equity_base: total_equity_base,
      total_assets_base: total_assets_base,
      actual_equity_pct: actual_equity_pct,
      target_equity_pct: target_equity_pct,
      allocation_gap_pct: allocation_gap_pct,
      investor_profile: investor_profile,
      total_unrealized_pnl_base: if(has_cost_basis?, do: Float.round(total_unrealized_base, 2), else: nil),
      unrealized_pnl_pct: unrealized_pnl_pct,
      concentrated_positions: concentrated
    }
  end

  def get_position_by_ticker(user_id, raw_ticker) when is_binary(user_id) and is_binary(raw_ticker) do
    up = raw_ticker |> String.trim() |> String.upcase()
    Enum.find(list_equity_positions(user_id), &(&1.ticker == up))
  end

  def list_trades(user_id, opts \\ []) when is_binary(user_id) do
    ticker = Keyword.get(opts, :ticker)
    side = Keyword.get(opts, :side)

    query =
      from t in EquityTrade,
        where: t.user_id == ^user_id,
        order_by: [desc: t.executed_at, desc: t.created_at]

    query =
      if is_binary(ticker) and String.trim(ticker) != "" do
        up = ticker |> String.trim() |> String.upcase()
        from t in query, where: fragment("upper(?)", t.ticker) == ^up
      else
        query
      end

    query =
      if side in ["buy", "sell"] do
        from t in query, where: t.side == ^side
      else
        query
      end

    Repo.all(query)
  end

  def list_valuations_for_asset(user_id, asset_id) when is_binary(user_id) and is_binary(asset_id) do
    case Repo.one(from a in Asset, where: a.user_id == ^user_id and a.id == ^asset_id) do
      nil ->
        []

      _ ->
        Repo.all(
          from v in Valuation,
            where: v.asset_id == ^asset_id,
            order_by: [desc: v.valued_at, desc: v.created_at]
        )
    end
  end

  @doc """
  Records a Buy decision:
  - Enforces current Investor Profile standing.
  - Creates a new equity `assets` row if not yet owned, or increments `quantity` on the existing equity.
  - Appends a `valuations` row with the execution price so Wanaka Personal Financial reflects the new value immediately.
  - Logs an `equity_trades` journal row for cost-basis and P&L tracking.
  """
  def record_buy(user_id, params) when is_binary(user_id) and is_map(params) do
    with :ok <- require_current_investor_profile(user_id),
         {:ok, req} <- parse_trade_params(params, "buy") do
      now = DateTime.utc_now()
      note = "Buy +#{fmt_qty(req.quantity)} @ #{Decimal.round(req.price, 2)} #{req.currency}"

      Repo.transaction(fn ->
        existing = find_user_equity(user_id, req.ticker)

        asset =
          case existing do
            nil ->
              %Asset{
                id: Ecto.UUID.generate(),
                user_id: user_id,
                kind: "asset",
                name: req.ticker,
                category: "equity",
                currency: req.currency,
                notes: req.thesis_note,
                quantity: req.quantity,
                created_at: now,
                updated_at: now
              }
              |> Repo.insert!()

            %Asset{} = a ->
              if a.currency != req.currency do
                Repo.rollback("Existing #{a.name} holding is tracked in #{a.currency}. Use #{a.currency} for this trade.")
              end

              current_qty = a.quantity || Decimal.new(0)
              new_qty = Decimal.add(current_qty, req.quantity)

              {_, [updated | _]} =
                from(x in Asset, where: x.id == ^a.id and x.user_id == ^user_id, select: x)
                |> Repo.update_all(set: [quantity: new_qty, updated_at: now])

              updated
          end

        valuation =
          %Valuation{
            id: Ecto.UUID.generate(),
            asset_id: asset.id,
            value: Decimal.round(req.price, 2),
            valued_at: req.executed_at,
            note: note,
            created_at: now
          }
          |> Repo.insert!()

        trade =
          %EquityTrade{
            id: Ecto.UUID.generate(),
            user_id: user_id,
            asset_id: asset.id,
            ticker: req.ticker,
            side: "buy",
            quantity: req.quantity,
            price: req.price,
            fees: req.fees,
            currency: asset.currency,
            executed_at: req.executed_at,
            thesis_note: req.thesis_note,
            report_id: req.report_id,
            created_at: now
          }
          |> Repo.insert!()

        %{asset: asset, valuation: valuation, trade: trade}
      end)
      |> case do
        {:ok, res} ->
          Events.broadcast(user_id, :portfolio_changed)
          {:ok, res}

        {:error, msg} ->
          {:error, msg}
      end
    end
  end

  @doc """
  Records a Sell decision:
  - Enforces current Investor Profile standing.
  - Decrements `assets.quantity` and appends a `valuations` row on partial sell.
  - On full close (`sell_qty == current_qty`), removes the `assets` row (matching
    Wanaka's `CHECK (quantity > 0)` constraint) while preserving the complete
    realized P&L history in `equity_trades` (`asset_id` becomes `NULL`).
  """
  def record_sell(user_id, params) when is_binary(user_id) and is_map(params) do
    with :ok <- require_current_investor_profile(user_id),
         {:ok, req} <- parse_trade_params(params, "sell") do
      now = DateTime.utc_now()
      note = "Sell -#{fmt_qty(req.quantity)} @ #{Decimal.round(req.price, 2)} #{req.currency}"

      Repo.transaction(fn ->
        asset =
          case find_user_equity(user_id, req.ticker) do
            nil -> Repo.rollback("You do not currently hold #{req.ticker}.")
            a -> a
          end

        current_qty = asset.quantity

        cond do
          is_nil(current_qty) ->
            Repo.rollback("#{asset.name} has no share quantity set yet. Set shares held before recording a sell.")

          Decimal.compare(req.quantity, current_qty) == :gt ->
            Repo.rollback("Cannot sell #{fmt_qty(req.quantity)} shares; only #{fmt_qty(current_qty)} held.")

          Decimal.compare(req.quantity, current_qty) == :eq ->
            trade =
              %EquityTrade{
                id: Ecto.UUID.generate(),
                user_id: user_id,
                asset_id: nil,
                ticker: req.ticker,
                side: "sell",
                quantity: req.quantity,
                price: req.price,
                fees: req.fees,
                currency: asset.currency,
                executed_at: req.executed_at,
                thesis_note: req.thesis_note,
                report_id: req.report_id,
                created_at: now
              }
              |> Repo.insert!()

            Repo.delete_all(from a in Asset, where: a.id == ^asset.id and a.user_id == ^user_id)
            %{asset: nil, valuation: nil, trade: trade, closed: true}

          true ->
            remaining = Decimal.sub(current_qty, req.quantity)

            {_, [updated | _]} =
              from(x in Asset, where: x.id == ^asset.id and x.user_id == ^user_id, select: x)
              |> Repo.update_all(set: [quantity: remaining, updated_at: now])

            valuation =
              %Valuation{
                id: Ecto.UUID.generate(),
                asset_id: updated.id,
                value: Decimal.round(req.price, 2),
                valued_at: req.executed_at,
                note: note,
                created_at: now
              }
              |> Repo.insert!()

            trade =
              %EquityTrade{
                id: Ecto.UUID.generate(),
                user_id: user_id,
                asset_id: updated.id,
                ticker: req.ticker,
                side: "sell",
                quantity: req.quantity,
                price: req.price,
                fees: req.fees,
                currency: updated.currency,
                executed_at: req.executed_at,
                thesis_note: req.thesis_note,
                report_id: req.report_id,
                created_at: now
              }
              |> Repo.insert!()

            %{asset: updated, valuation: valuation, trade: trade, closed: false}
        end
      end)
      |> case do
        {:ok, res} ->
          Events.broadcast(user_id, :portfolio_changed)
          {:ok, res}

        {:error, msg} ->
          {:error, msg}
      end
    end
  end

  # ------------------------------------------------------------------ Cost Basis & P&L Math

  @doc """
  Computes weighted-average cost basis, unrealized P&L, and realized P&L from
  chronological `equity_trades` for a ticker.
  """
  def compute_cost_stats([], _current_qty, _current_price) do
    %{avg_cost: nil, cost_basis: nil, unrealized_pnl: nil, unrealized_pnl_pct: nil, realized_pnl: 0.0}
  end

  def compute_cost_stats(trades, current_qty, current_price) do
    chronological =
      Enum.sort_by(trades, fn t -> {Date.to_iso8601(t.executed_at), DateTime.to_iso8601(t.created_at)} end)

    {tracked_qty, total_cost, realized} =
      Enum.reduce(chronological, {0.0, 0.0, 0.0}, fn t, {q, cost, real} ->
        tq = Decimal.to_float(t.quantity)
        tp = Decimal.to_float(t.price)
        tf = Decimal.to_float(t.fees || Decimal.new(0))

        case t.side do
          "buy" ->
            {q + tq, cost + tq * tp + tf, real}

          "sell" ->
            if q > 0 do
              avg = cost / q
              sold_qty = min(tq, q)
              proceeds = tq * tp - tf
              new_real = real + (proceeds - sold_qty * avg)
              new_q = max(0.0, q - tq)
              new_cost = if new_q <= 1.0e-9, do: 0.0, else: max(0.0, cost - sold_qty * avg)
              {new_q, new_cost, new_real}
            else
              {q, cost, real}
            end
        end
      end)

    if tracked_qty > 1.0e-9 and total_cost > 0 do
      avg_cost = Float.round(total_cost / tracked_qty, 4)
      eff_qty = if is_number(current_qty) and current_qty > 0, do: current_qty, else: tracked_qty
      basis = Float.round(avg_cost * eff_qty, 2)
      mkt = Float.round(current_price * eff_qty, 2)
      unrealized = Float.round(mkt - basis, 2)
      unrealized_pct = if basis > 0, do: Float.round(unrealized / basis * 100.0, 2), else: nil

      %{
        avg_cost: avg_cost,
        cost_basis: basis,
        unrealized_pnl: unrealized,
        unrealized_pnl_pct: unrealized_pct,
        realized_pnl: Float.round(realized, 2)
      }
    else
      %{
        avg_cost: nil,
        cost_basis: nil,
        unrealized_pnl: nil,
        unrealized_pnl_pct: nil,
        realized_pnl: Float.round(realized, 2)
      }
    end
  end

  # ------------------------------------------------------------------ Helpers

  defp require_current_investor_profile(user_id) do
    case InvestorProfiles.check_standing(user_id) do
      {:current, _} -> :ok
      :missing -> {:error, :investor_profile_required, "Complete your Investor Profile before recording trades."}
      {:expired, _} -> {:error, :investor_profile_expired, "Review your annual Investor Profile before recording trades."}
    end
  end

  defp find_user_equity(user_id, ticker) do
    up = String.upcase(String.trim(ticker))

    Repo.one(
      from a in Asset,
        where:
          a.user_id == ^user_id and a.kind == "asset" and a.category == "equity" and
            fragment("upper(trim(?))", a.name) == ^up,
        limit: 1
    )
  end

  defp parse_trade_params(params, side) do
    with {:ok, ticker} <- Validation.normalize_ticker(params["ticker"] || params[:ticker]),
         {:ok, qty} <- parse_pos_dec(params["quantity"] || params[:quantity], "Quantity"),
         {:ok, price} <- parse_non_neg_dec(params["price"] || params[:price], "Execution price"),
         {:ok, fees} <- parse_opt_non_neg_dec(params["fees"] || params[:fees], "Fees"),
         {:ok, currency} <- parse_curr(params["currency"] || params[:currency] || "USD"),
         {:ok, executed_at} <- parse_date_or_today(params["executed_at"] || params[:executed_at]),
         {:ok, report_id} <- parse_opt_uuid(params["report_id"] || params[:report_id]) do
      note = Validation.normalize_optional(params["thesis_note"] || params[:thesis_note])

      {:ok,
       %{
         side: side,
         ticker: ticker,
         quantity: Decimal.round(qty, 6),
         price: Decimal.round(price, 4),
         fees: Decimal.round(fees, 2),
         currency: currency,
         executed_at: executed_at,
         thesis_note: note && String.slice(note, 0, 500),
         report_id: report_id
       }}
    end
  end

  defp parse_pos_dec(val, label) do
    case Validation.parse_decimal(val) do
      {:ok, d} ->
        if Decimal.compare(d, 0) == :gt, do: {:ok, d}, else: {:error, "#{label} must be greater than 0."}

      :error ->
        {:error, "#{label} must be a valid positive number."}
    end
  end

  defp parse_non_neg_dec(val, label) do
    case Validation.parse_decimal(val) do
      {:ok, d} ->
        if Decimal.compare(d, 0) != :lt, do: {:ok, d}, else: {:error, "#{label} must be 0 or greater."}

      :error ->
        {:error, "#{label} must be a valid number."}
    end
  end

  defp parse_opt_non_neg_dec(nil, _label), do: {:ok, Decimal.new(0)}
  defp parse_opt_non_neg_dec("", _label), do: {:ok, Decimal.new(0)}
  defp parse_opt_non_neg_dec(val, label), do: parse_non_neg_dec(val, label)

  defp parse_curr(val) when is_binary(val) do
    up = String.upcase(String.trim(val))
    if Validation.valid_currency?(up), do: {:ok, up}, else: {:error, "Currency must be a 3-letter ISO code."}
  end

  defp parse_curr(_), do: {:error, "Currency is required."}

  defp parse_date_or_today(nil), do: {:ok, Date.utc_today()}
  defp parse_date_or_today(""), do: {:ok, Date.utc_today()}

  defp parse_date_or_today(raw) do
    case Validation.parse_iso_date(raw) do
      {:ok, d} -> {:ok, d}
      :error -> {:error, "Trade date must be YYYY-MM-DD."}
    end
  end

  defp parse_opt_uuid(nil), do: {:ok, nil}
  defp parse_opt_uuid(""), do: {:ok, nil}

  defp parse_opt_uuid(raw) do
    case Validation.parse_uuid(raw) do
      {:ok, id} -> {:ok, id}
      :error -> {:error, "Invalid report reference."}
    end
  end

  defp latest_valuations_by_asset_ids([]), do: %{}

  defp latest_valuations_by_asset_ids(ids) do
    Repo.all(
      from v in Valuation,
        where: v.asset_id in ^ids,
        order_by: [desc: v.valued_at, desc: v.created_at]
    )
    |> Enum.reduce(%{}, fn v, acc -> Map.put_new(acc, v.asset_id, v) end)
  end

  defp trades_grouped_by_ticker(user_id) do
    Repo.all(from t in EquityTrade, where: t.user_id == ^user_id)
    |> Enum.group_by(&String.upcase(String.trim(&1.ticker)))
  end

  defp fmt_qty(%Decimal{} = d) do
    d |> Decimal.normalize() |> Decimal.to_string(:normal)
  end
end
