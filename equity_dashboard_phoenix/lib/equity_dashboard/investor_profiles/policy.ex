defmodule EquityDashboard.InvestorProfiles.Policy do
  @moduledoc """
  Yearly investor-profile review policy matching `PersonalFinancial.InvestorProfiles.Policy`.
  """

  def review_due_at(%DateTime{} = dt) do
    year = dt.year + 1
    max_day = Date.days_in_month(Date.new!(year, dt.month, 1))
    %{dt | year: year, day: min(dt.day, max_day)}
  end

  def standing(_now, nil), do: :missing

  def standing(%DateTime{} = now, %DateTime{} = last_assessed_at) do
    due = review_due_at(last_assessed_at)

    if DateTime.compare(now, due) in [:gt, :eq] do
      {:expired, due}
    else
      {:current, due}
    end
  end
end
