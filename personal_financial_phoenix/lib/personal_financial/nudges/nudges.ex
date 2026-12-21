defmodule PersonalFinancial.Nudges do
  @moduledoc """
  Behavioral spending nudges and North Star savings goal context (ungated by
  investor profile), matching `NudgeController.hs`.
  """
  import Ecto.Query

  alias PersonalFinancial.{Events, Expenses, JsonNumber, Preferences, Repo, Validation}
  alias PersonalFinancial.Fx.{Cache, Math}
  alias PersonalFinancial.Nudges.{Analysis, NudgeGoal, NudgeLog}

  @resolve_outcomes ~w(avoided spent dismissed)

  def export_data(user_id) do
    goal = Repo.get(NudgeGoal, user_id)
    logs = list_nudge_rows(user_id, nil)
    %{goal: goal && to_goal_dto(goal), logs: Enum.map(logs, &to_log_dto/1)}
  end

  def get_dashboard(user_id) do
    goal = Repo.get(NudgeGoal, user_id)
    base_curr = Preferences.get_preferences(user_id).baseCurrency
    logs = list_nudge_rows(user_id, 50)

    %{
      goal: goal && to_goal_dto(goal),
      stats: compute_stats(goal, base_curr, logs),
      recentNudges: logs |> Enum.take(20) |> Enum.map(&to_log_dto/1)
    }
  end

  def list_history(user_id, raw_limit \\ nil) do
    lim =
      case raw_limit do
        n when is_integer(n) -> min(100, max(1, n))
        _ -> 20
      end

    user_id |> list_nudge_rows(lim) |> Enum.map(&to_log_dto/1)
  end

  def upsert_goal(user_id, params) do
    with {:ok, req} <- parse_upsert_goal(params),
         :ok <- validate_goal(req) do
      existing = Repo.get(NudgeGoal, user_id)
      now = DateTime.utc_now()

      cats =
        case req.target_categories do
          nil -> if(existing, do: existing.target_categories, else: encode_categories(Analysis.default_impulsive_categories()))
          list -> encode_categories(list)
        end

      notif =
        if is_nil(req.notifications_enabled) do
          if(existing, do: existing.notifications_enabled, else: true)
        else
          req.notifications_enabled
        end

      cur_amt =
        if is_nil(req.current_amount) do
          if(existing, do: existing.current_amount, else: Decimal.new(0))
        else
          req.current_amount
        end

      rescued = if(existing, do: existing.rescued_cash_total, else: Decimal.new(0))
      created_at = if(existing, do: existing.created_at, else: now)

      row = %NudgeGoal{
        user_id: user_id,
        goal_name: String.trim(req.goal_name),
        target_amount: req.target_amount,
        current_amount: cur_amt,
        rescued_cash_total: rescued,
        currency: req.currency,
        target_categories: cats,
        notifications_enabled: notif,
        created_at: created_at,
        updated_at: now
      }

      saved =
        Repo.insert!(row,
          on_conflict: [
            set: [
              goal_name: row.goal_name,
              target_amount: row.target_amount,
              current_amount: row.current_amount,
              currency: row.currency,
              target_categories: row.target_categories,
              notifications_enabled: row.notifications_enabled,
              updated_at: now
            ]
          ],
          conflict_target: [:user_id]
        )

      Events.broadcast(user_id, :nudges_changed)
      {:ok, to_goal_dto(saved)}
    end
  end

  def analyze(user_id, tz_offset \\ 0, lookback \\ 90) do
    now = DateTime.utc_now()
    today = DateTime.to_date(now)
    lookback_days = max(7, min(365, lookback))
    from_day = Date.add(today, -lookback_days)

    goal = Repo.get(NudgeGoal, user_id)
    base_curr = if(goal, do: goal.currency, else: Preferences.get_preferences(user_id).baseCurrency)
    target_cats = if(goal, do: decode_categories(goal.target_categories), else: Analysis.default_impulsive_categories())

    fx = Cache.get_fx_rates(base_curr)
    exps = Expenses.list_expense_rows(user_id, from_day, today)

    case Analysis.analyze_spending(exps, target_cats, tz_offset, fx, goal && goal.goal_name) do
      {:error, {:insufficient_expenses, count}} ->
        {:error, 422, "INSUFFICIENT_EXPENSE_DATA",
         "Record at least #{Analysis.min_expenses_for_analysis()} expenses in the last #{lookback_days} days to detect spending windows (currently #{count})."}

      {:error, :no_impulsive_pattern} ->
        {:error, 422, "NO_IMPULSIVE_PATTERN",
         "No spending found in your monitored categories yet. Log a few expenses or adjust your monitored categories in Nudge settings."}

      {:ok, out} ->
        nid = Ecto.UUID.generate()
        best = out.top_cluster
        trig = out.trigger_time

        %NudgeLog{
          id: nid,
          user_id: user_id,
          critical_day: best.day,
          critical_category: best.category,
          critical_hour: best.hour,
          trigger_day: trig.day,
          trigger_hour: trig.hour,
          trigger_minute: trig.minute,
          vulnerability_score: Decimal.from_float(best.vulnerabilityScore * 1.0) |> Decimal.round(2),
          nudge_message: out.suggested_message,
          estimated_saved: best.average_spent_dec,
          currency: base_curr,
          outcome: "pending",
          actual_saved: nil,
          created_at: now,
          resolved_at: nil
        }
        |> Repo.insert!()

        Events.broadcast(user_id, :nudges_changed)

        {:ok,
         %{
           loggedNudgeId: nid,
           calculatedAt: DateTime.to_iso8601(now),
           currency: base_curr,
           analyzedExpensesCount: out.analyzed_count,
           criticalDay: best.day,
           criticalCategory: best.category,
           averageCriticalHour: best.hour,
           vulnerabilityScore: best.vulnerabilityScore,
           estimatedSavings: JsonNumber.encode(best.average_spent_dec),
           triggerTime: trig,
           suggestedMessage: out.suggested_message,
           topClusters: out.top_clusters,
           missingRates: out.missing_rates
         }}
    end
  end

  def resolve(user_id, nudge_id, params) do
    with {:ok, req} <- parse_resolve(params),
         :ok <- validate_resolve(req) do
      case Repo.one(from n in NudgeLog, where: n.user_id == ^user_id and n.id == ^nudge_id) do
        nil ->
          {:error, 404, "NUDGE_NOT_FOUND", "No nudge with this id."}

        existing ->
          now = DateTime.utc_now()
          goal = Repo.get(NudgeGoal, user_id)

          actual =
            if req.outcome == "avoided" do
              req.actual_saved || existing.estimated_saved
            else
              nil
            end

          credit =
            case {req.outcome, actual, goal} do
              {"avoided", %Decimal{} = saved_amt, %NudgeGoal{} = g} ->
                if g.currency == existing.currency do
                  saved_amt
                else
                  fx = Cache.get_fx_rates(g.currency)

                  case Math.to_base(fx, existing.currency) do
                    nil -> nil
                    factor -> Analysis.round_money(Decimal.to_float(saved_amt) * factor)
                  end
                end

              _ ->
                nil
            end

          result =
            Repo.transaction(fn ->
              case Repo.one(
                     from n in NudgeLog,
                       where: n.user_id == ^user_id and n.id == ^nudge_id,
                       lock: "FOR UPDATE"
                   ) do
                nil ->
                  Repo.rollback(:not_found)

                %NudgeLog{outcome: outcome} when outcome != "pending" ->
                  Repo.rollback(:already_resolved)

                %NudgeLog{} ->
                  {_, [updated | _]} =
                    from(n in NudgeLog, where: n.user_id == ^user_id and n.id == ^nudge_id, select: n)
                    |> Repo.update_all(
                      set: [outcome: req.outcome, actual_saved: actual, resolved_at: now]
                    )

                  if credit do
                    from(g in NudgeGoal, where: g.user_id == ^user_id)
                    |> Repo.update_all(
                      inc: [rescued_cash_total: credit, current_amount: credit],
                      set: [updated_at: now]
                    )
                  end

                  updated
              end
            end)

          case result do
            {:ok, updated} ->
              Events.broadcast(user_id, :nudges_changed)
              {:ok, to_log_dto(updated)}
            {:error, :not_found} -> {:error, 404, "NUDGE_NOT_FOUND", "No nudge with this id."}
            {:error, :already_resolved} -> {:error, 409, "NUDGE_ALREADY_RESOLVED", "This nudge has already been resolved."}
          end
      end
    end
  end

  # ------------------------------------------------------------------ Helpers & DTOs

  defp list_nudge_rows(user_id, limit) do
    base = from n in NudgeLog, where: n.user_id == ^user_id, order_by: [desc: n.created_at]
    query = if limit, do: from(n in base, limit: ^limit), else: base
    Repo.all(query)
  end

  def encode_categories(cats) do
    valid = Expenses.categories()

    cleaned =
      cats
      |> Enum.filter(&(&1 in valid))
      |> Enum.uniq()

    if cleaned == [] do
      Enum.join(Analysis.default_impulsive_categories(), ",")
    else
      Enum.join(cleaned, ",")
    end
  end

  def decode_categories(raw) when is_binary(raw) do
    parts = raw |> String.split(",") |> Enum.map(&String.trim/1) |> Enum.reject(&(&1 == ""))
    if parts == [], do: Analysis.default_impulsive_categories(), else: parts
  end

  def decode_categories(_), do: Analysis.default_impulsive_categories()

  def to_goal_dto(%NudgeGoal{} = g) do
    pct =
      if Decimal.compare(g.target_amount, 0) != :gt do
        0
      else
        raw = Decimal.to_float(g.current_amount) / Decimal.to_float(g.target_amount) * 100.0
        max(0, min(100, round(raw)))
      end

    %{
      goalName: g.goal_name,
      targetAmount: JsonNumber.encode(g.target_amount),
      currentAmount: JsonNumber.encode(g.current_amount),
      rescuedCashTotal: JsonNumber.encode(g.rescued_cash_total),
      currency: g.currency,
      targetCategories: decode_categories(g.target_categories),
      notificationsEnabled: g.notifications_enabled,
      progressPct: pct,
      createdAt: DateTime.to_iso8601(g.created_at),
      updatedAt: DateTime.to_iso8601(g.updated_at)
    }
  end

  def to_log_dto(%NudgeLog{} = n) do
    %{
      id: n.id,
      criticalDay: n.critical_day,
      criticalCategory: n.critical_category,
      criticalHour: n.critical_hour,
      triggerTime: %{
        day: n.trigger_day,
        hour: n.trigger_hour,
        minute: n.trigger_minute
      },
      vulnerabilityScore: Decimal.to_float(n.vulnerability_score),
      nudgeMessage: n.nudge_message,
      estimatedSaved: JsonNumber.encode(n.estimated_saved),
      currency: n.currency,
      outcome: n.outcome,
      actualSaved: JsonNumber.encode(n.actual_saved),
      createdAt: DateTime.to_iso8601(n.created_at),
      resolvedAt: n.resolved_at && DateTime.to_iso8601(n.resolved_at)
    }
  end

  def compute_stats(goal, fallback_curr, logs) do
    pending = Enum.count(logs, &(&1.outcome == "pending"))
    avoided = Enum.count(logs, &(&1.outcome == "avoided"))
    spent = Enum.count(logs, &(&1.outcome == "spent"))
    dismissed = Enum.count(logs, &(&1.outcome == "dismissed"))
    decided = avoided + spent
    rate = if decided == 0, do: 0, else: round(avoided / decided * 100.0)

    rescued =
      if goal do
        goal.rescued_cash_total
      else
        logs
        |> Enum.filter(&(&1.outcome == "avoided"))
        |> Enum.reduce(Decimal.new(0), fn n, acc -> Decimal.add(acc, n.actual_saved || n.estimated_saved) end)
      end

    %{
      totalNudges: length(logs),
      pendingCount: pending,
      avoidedCount: avoided,
      spentCount: spent,
      dismissedCount: dismissed,
      avoidanceRatePct: rate,
      rescuedCashTotal: JsonNumber.encode(rescued),
      currency: if(goal, do: goal.currency, else: fallback_curr)
    }
  end

  defp parse_upsert_goal(%{"goalName" => name, "targetAmount" => raw_target, "currency" => currency} = params)
       when is_binary(name) and is_number(raw_target) and is_binary(currency) do
    cats = Map.get(params, "targetCategories")
    notif = Map.get(params, "notificationsEnabled")

    cond do
      not (is_nil(cats) or (is_list(cats) and Enum.all?(cats, &is_binary/1))) ->
        {:error, :bad_request, "key \"targetCategories\" must be a list of strings"}

      not (is_nil(notif) or is_boolean(notif)) ->
        {:error, :bad_request, "key \"notificationsEnabled\" must be a boolean"}

      true ->
        with {:ok, target} <- JsonNumber.parse(raw_target),
             {:ok, current} <- parse_opt_number(Map.get(params, "currentAmount"), "currentAmount") do
          {:ok,
           %{
             goal_name: name,
             target_amount: target,
             current_amount: current,
             currency: currency,
             target_categories: cats,
             notifications_enabled: notif
           }}
        end
    end
  end

  defp parse_upsert_goal(_), do: {:error, :bad_request, "invalid nudge goal payload"}

  defp validate_goal(req) do
    max_amt = Decimal.new("1000000000000")
    valid_cats = Expenses.categories()

    cur_check =
      case req.current_amount do
        nil ->
          nil

        c ->
          cond do
            Decimal.compare(c, 0) == :lt or Decimal.compare(c, max_amt) == :gt ->
              {"currentAmount", "Must be between 0 and 1,000,000,000,000"}

            not JsonNumber.max_scale?(c, 2) ->
              {"currentAmount", "Use at most 2 decimal places"}

            true ->
              nil
          end
      end

    cats_check =
      case req.target_categories do
        nil ->
          nil

        [] ->
          {"targetCategories", "Select at least one category to monitor"}

        cats ->
          bad = Enum.reject(cats, &(&1 in valid_cats))
          Validation.check(bad == [], "targetCategories", "Unknown category: #{Enum.join(bad, ", ")}")
      end

    Validation.run_checks([
      Validation.require_text("goalName", 80, req.goal_name),
      Validation.check(
        Decimal.compare(req.target_amount, 0) == :gt and Decimal.compare(req.target_amount, max_amt) != :gt,
        "targetAmount",
        "Must be more than 0 and at most 1,000,000,000,000"
      ),
      Validation.check(JsonNumber.max_scale?(req.target_amount, 2), "targetAmount", "Use at most 2 decimal places"),
      cur_check,
      Validation.currency_code("currency", req.currency),
      cats_check
    ])
  end

  defp parse_resolve(%{"outcome" => outcome} = params) when is_binary(outcome) do
    with {:ok, actual} <- parse_opt_number(Map.get(params, "actualSaved"), "actualSaved") do
      {:ok, %{outcome: outcome, actual_saved: actual}}
    end
  end

  defp parse_resolve(_), do: {:error, :bad_request, "key \"outcome\" must be a string"}

  defp validate_resolve(req) do
    max_amt = Decimal.new("1000000000000")

    actual_check =
      case req.actual_saved do
        nil ->
          nil

        a ->
          cond do
            Decimal.compare(a, 0) == :lt or Decimal.compare(a, max_amt) == :gt ->
              {"actualSaved", "Must be between 0 and 1,000,000,000,000"}

            not JsonNumber.max_scale?(a, 2) ->
              {"actualSaved", "Use at most 2 decimal places"}

            true ->
              nil
          end
      end

    Validation.run_checks([
      Validation.one_of("outcome", @resolve_outcomes, req.outcome),
      actual_check
    ])
  end

  defp parse_opt_number(nil, _field), do: {:ok, nil}
  defp parse_opt_number(n, _field) when is_number(n), do: JsonNumber.parse(n)
  defp parse_opt_number(_, field), do: {:error, :bad_request, "key #{inspect(field)} must be a number or null"}
end
