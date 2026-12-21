defmodule PersonalFinancial.InvestorProfiles do
  @moduledoc """
  Investor profile assessment persistence, scoring, and yearly-review standing.
  """
  alias PersonalFinancial.InvestorProfiles.{InvestorProfile, Policy, Scoring}
  alias PersonalFinancial.{Events, JsonNumber, Repo, Validation}

  @experience_levels ~w(beginner intermediate advanced)
  @drop_reactions ~w(sell_everything sell_some hold buy_more)

  def get_investor_profile(user_id, now \\ DateTime.utc_now()) when is_binary(user_id) do
    case Repo.get(InvestorProfile, user_id) do
      %InvestorProfile{} = p -> {:ok, to_dto(p, now)}
      nil -> {:error, 404, "INVESTOR_PROFILE_NOT_FOUND", "No investor profile yet: take the assessment."}
    end
  end

  def check_standing(user_id, now \\ DateTime.utc_now()) when is_binary(user_id) do
    last_assessed =
      case Repo.get(InvestorProfile, user_id) do
        %InvestorProfile{updated_at: updated_at} -> updated_at
        nil -> nil
      end

    Policy.standing(now, last_assessed)
  end

  def assess(user_id, params, now \\ DateTime.utc_now()) when is_binary(user_id) do
    with {:ok, %{capacity: cap, tolerance: tol}} <- parse_assessment(params),
         :ok <- validate_assessment(cap, tol) do
      ev = Scoring.evaluate(cap, tol)
      alloc = ev.target_allocation

      created_at =
        case Repo.get(InvestorProfile, user_id) do
          %InvestorProfile{created_at: existing_created} -> existing_created
          nil -> now
        end

      record = %InvestorProfile{
        user_id: user_id,
        time_horizon_years: cap.time_horizon_years,
        emergency_fund_months: cap.emergency_fund_months,
        investable_amount: cap.investable_amount,
        monthly_contribution: cap.monthly_contribution,
        currency: cap.currency,
        experience_level: tol.experience_level,
        max_acceptable_loss_pct: tol.max_acceptable_loss_pct,
        market_drop_reaction: tol.market_drop_reaction,
        esg_preference: tol.esg_preference,
        capacity_score: ev.capacity_score,
        tolerance_score: ev.tolerance_score,
        risk_score: ev.risk_score,
        risk_tier: ev.risk_tier,
        equities_pct: alloc.equities_pct,
        fixed_income_pct: alloc.fixed_income_pct,
        alternatives_pct: alloc.alternatives_pct,
        cash_pct: alloc.cash_pct,
        created_at: created_at,
        updated_at: now
      }

      saved =
        Repo.insert!(record,
          on_conflict: [
            set: [
              time_horizon_years: record.time_horizon_years,
              emergency_fund_months: record.emergency_fund_months,
              investable_amount: record.investable_amount,
              monthly_contribution: record.monthly_contribution,
              currency: record.currency,
              experience_level: record.experience_level,
              max_acceptable_loss_pct: record.max_acceptable_loss_pct,
              market_drop_reaction: record.market_drop_reaction,
              esg_preference: record.esg_preference,
              capacity_score: record.capacity_score,
              tolerance_score: record.tolerance_score,
              risk_score: record.risk_score,
              risk_tier: record.risk_tier,
              equities_pct: record.equities_pct,
              fixed_income_pct: record.fixed_income_pct,
              alternatives_pct: record.alternatives_pct,
              cash_pct: record.cash_pct,
              updated_at: now
            ]
          ],
          conflict_target: [:user_id]
        )

      Events.broadcast(user_id, :investor_profile_changed)
      {:ok, to_dto(saved, now)}
    end
  end

  def parse_assessment(%{"capacity" => cap, "tolerance" => tol})
      when is_map(cap) and is_map(tol) do
    with {:ok, parsed_cap} <- parse_capacity(cap),
         {:ok, parsed_tol} <- parse_tolerance(tol) do
      {:ok, %{capacity: parsed_cap, tolerance: parsed_tol}}
    end
  end

  def parse_assessment(_), do: {:error, :bad_request, "expected capacity and tolerance objects"}

  defp parse_capacity(%{
         "timeHorizonYears" => years,
         "emergencyFundMonths" => months,
         "investableAmount" => raw_investable,
         "monthlyContribution" => raw_monthly,
         "currency" => currency
       })
       when is_integer(years) and is_integer(months) and is_binary(currency) do
    with {:ok, investable} <- JsonNumber.parse(raw_investable),
         {:ok, monthly} <- JsonNumber.parse(raw_monthly) do
      {:ok,
       %{
         time_horizon_years: years,
         emergency_fund_months: months,
         investable_amount: investable,
         monthly_contribution: monthly,
         currency: currency
       }}
    else
      :error -> {:error, :bad_request, "investableAmount and monthlyContribution must be numbers"}
    end
  end

  defp parse_capacity(_), do: {:error, :bad_request, "invalid capacity object"}

  defp parse_tolerance(%{
         "experienceLevel" => exp,
         "maxAcceptableLossPct" => max_loss,
         "marketDropReaction" => reaction,
         "esgPreference" => esg
       })
       when is_binary(exp) and is_integer(max_loss) and is_binary(reaction) and is_boolean(esg) do
    cond do
      exp not in @experience_levels ->
        {:error, :bad_request, "experienceLevel must be one of: #{Enum.join(@experience_levels, ", ")}"}

      reaction not in @drop_reactions ->
        {:error, :bad_request, "marketDropReaction must be one of: #{Enum.join(@drop_reactions, ", ")}"}

      true ->
        {:ok,
         %{
           experience_level: exp,
           max_acceptable_loss_pct: max_loss,
           market_drop_reaction: reaction,
           esg_preference: esg
         }}
    end
  end

  defp parse_tolerance(_), do: {:error, :bad_request, "invalid tolerance object"}

  def validate_assessment(cap, tol) do
    checks =
      [
        Validation.check(cap.time_horizon_years in 1..60, "capacity.timeHorizonYears", "Must be between 1 and 60 years"),
        Validation.check(cap.emergency_fund_months in 0..120, "capacity.emergencyFundMonths", "Must be between 0 and 120 months"),
        Validation.check(Decimal.compare(cap.investable_amount, 0) == :gt, "capacity.investableAmount", "Must be more than 0"),
        Validation.currency_code("capacity.currency", cap.currency),
        Validation.check(tol.max_acceptable_loss_pct in 0..100, "tolerance.maxAcceptableLossPct", "Must be between 0 and 100")
      ] ++
        Validation.money_checks("capacity.investableAmount", cap.investable_amount) ++
        Validation.money_checks("capacity.monthlyContribution", cap.monthly_contribution)

    Validation.run_checks(checks)
  end

  def to_dto(%InvestorProfile{} = p, now \\ DateTime.utc_now()) do
    due_at = Policy.review_due_at(p.updated_at)

    review_required? =
      case Policy.standing(now, p.updated_at) do
        {:current, _} -> false
        _ -> true
      end

    %{
      capacity: %{
        timeHorizonYears: p.time_horizon_years,
        emergencyFundMonths: p.emergency_fund_months,
        investableAmount: JsonNumber.encode(p.investable_amount),
        monthlyContribution: JsonNumber.encode(p.monthly_contribution),
        currency: p.currency
      },
      tolerance: %{
        experienceLevel: p.experience_level,
        maxAcceptableLossPct: p.max_acceptable_loss_pct,
        marketDropReaction: p.market_drop_reaction,
        esgPreference: p.esg_preference
      },
      capacityScore: p.capacity_score,
      toleranceScore: p.tolerance_score,
      riskScore: p.risk_score,
      riskTier: p.risk_tier,
      targetAllocation: %{
        equitiesPct: p.equities_pct,
        fixedIncomePct: p.fixed_income_pct,
        alternativesPct: p.alternatives_pct,
        cashPct: p.cash_pct
      },
      createdAt: DateTime.to_iso8601(p.created_at),
      updatedAt: DateTime.to_iso8601(p.updated_at),
      reviewDueAt: DateTime.to_iso8601(due_at),
      reviewRequired: review_required?
    }
  end
end
