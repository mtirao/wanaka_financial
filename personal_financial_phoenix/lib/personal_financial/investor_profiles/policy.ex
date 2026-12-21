defmodule PersonalFinancial.InvestorProfiles.Policy do
  @moduledoc """
  Yearly investor-profile review policy ported 1:1 from `InvestorProfilePolicy.hs`.
  """

  @type standing :: :missing | {:expired, DateTime.t()} | {:current, DateTime.t()}

  @doc """
  One calendar year after the last assessment, clipping 29 February to 28 February.
  """
  @spec review_due_at(DateTime.t()) :: DateTime.t()
  def review_due_at(%DateTime{} = dt) do
    year = dt.year + 1
    max_day = Date.days_in_month(Date.new!(year, dt.month, 1))
    %{dt | year: year, day: min(dt.day, max_day)}
  end

  @spec standing(DateTime.t(), DateTime.t() | nil) :: standing()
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
