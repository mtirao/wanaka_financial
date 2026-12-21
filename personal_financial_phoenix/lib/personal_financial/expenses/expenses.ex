defmodule PersonalFinancial.Expenses do
  @moduledoc """
  Day-to-day spending context matching `ExpenseController.hs` and `ExpenseDTO.hs`.
  """
  import Ecto.Query

  alias PersonalFinancial.Expenses.Expense
  alias PersonalFinancial.{Events, JsonNumber, Repo, Validation}

  @categories ~w(
    groceries dining transportation entertainment fitness housing
    utilities health shopping education travel other
  )

  def categories, do: @categories

  # ------------------------------------------------------------------ Queries

  def list_expense_rows(user_id, from_day \\ nil, to_day \\ nil) do
    base = from e in Expense, where: e.user_id == ^user_id, order_by: [desc: e.date, desc: e.created_at]

    base =
      if from_day, do: from(e in base, where: e.date >= ^from_day), else: base

    base =
      if to_day, do: from(e in base, where: e.date <= ^to_day), else: base

    Repo.all(base)
  end

  def shopping_list_map(user_id) do
    from(sl in "shopping_lists",
      where: sl.user_id == ^user_id and not is_nil(sl.expense_id),
      select: {type(sl.expense_id, :binary_id), type(sl.id, :binary_id)}
    )
    |> Repo.all()
    |> Map.new()
  end

  # ------------------------------------------------------------------ API

  def list_expenses(user_id, from_day \\ nil, to_day \\ nil) do
    rows = list_expense_rows(user_id, from_day, to_day)
    links = shopping_list_map(user_id)
    Enum.map(rows, fn e -> to_dto(e, Map.get(links, e.id)) end)
  end

  def get_expense(user_id, expense_id) do
    case Repo.one(from e in Expense, where: e.user_id == ^user_id and e.id == ^expense_id) do
      nil ->
        expense_not_found()

      exp ->
        links = shopping_list_map(user_id)
        {:ok, to_dto(exp, Map.get(links, exp.id))}
    end
  end

  def create_expense(user_id, params, today \\ Date.utc_today()) do
    with {:ok, req} <- parse_expense(params),
         :ok <- validate_expense(today, req) do
      now = DateTime.utc_now()

      saved =
        %Expense{
          id: Ecto.UUID.generate(),
          user_id: user_id,
          date: req.date,
          spent_time: Validation.normalize_optional(req.spent_time),
          amount: req.amount,
          currency: req.currency,
          category: req.category,
          description: Validation.normalize_optional(req.description),
          created_at: now,
          updated_at: now
        }
        |> Repo.insert!()

      Events.broadcast(user_id, :expenses_changed)
      {:ok, to_dto(saved, nil)}
    end
  end

  def update_expense(user_id, expense_id, params, today \\ Date.utc_today()) do
    with {:ok, req} <- parse_expense(params),
         :ok <- validate_expense(today, req) do
      now = DateTime.utc_now()

      {count, rows} =
        from(e in Expense, where: e.user_id == ^user_id and e.id == ^expense_id, select: e)
        |> Repo.update_all(
          set: [
            date: req.date,
            spent_time: Validation.normalize_optional(req.spent_time),
            amount: req.amount,
            currency: req.currency,
            category: req.category,
            description: Validation.normalize_optional(req.description),
            updated_at: now
          ]
        )

      case {count, rows} do
        {0, _} ->
          expense_not_found()

        {_, [updated | _]} ->
          Events.broadcast(user_id, :expenses_changed)
          links = shopping_list_map(user_id)
          {:ok, to_dto(updated, Map.get(links, updated.id))}
      end
    end
  end

  def patch_expense(user_id, expense_id, params, today \\ Date.utc_today())

  def patch_expense(user_id, expense_id, params, today) when is_map(params) do
    case Repo.one(from e in Expense, where: e.user_id == ^user_id and e.id == ^expense_id) do
      nil ->
        expense_not_found()

      existing ->
        with {:ok, merged} <- merge_patch(existing, params),
             :ok <- validate_expense(today, merged) do
          now = DateTime.utc_now()

          {count, rows} =
            from(e in Expense, where: e.user_id == ^user_id and e.id == ^expense_id, select: e)
            |> Repo.update_all(
              set: [
                date: merged.date,
                spent_time: Validation.normalize_optional(merged.spent_time),
                amount: merged.amount,
                currency: merged.currency,
                category: merged.category,
                description: Validation.normalize_optional(merged.description),
                updated_at: now
              ]
            )

          case {count, rows} do
            {0, _} ->
              expense_not_found()

            {_, [updated | _]} ->
              links = shopping_list_map(user_id)
              {:ok, to_dto(updated, Map.get(links, updated.id))}
          end
        end
    end
  end

  def patch_expense(_user_id, _expense_id, _, _),
    do: {:error, :bad_request, "expected a JSON object"}

  def delete_expense(user_id, expense_id) do
    case from(e in Expense, where: e.user_id == ^user_id and e.id == ^expense_id) |> Repo.delete_all() do
      {0, _} ->
        expense_not_found()

      {_, _} ->
        Events.broadcast(user_id, :expenses_changed)
        :ok
    end
  end

  # ------------------------------------------------------------------ DTO

  def to_dto(%Expense{} = e, shopping_list_id \\ nil) do
    %{
      id: e.id,
      date: Date.to_iso8601(e.date),
      spentTime: e.spent_time,
      amount: JsonNumber.encode(e.amount),
      currency: e.currency,
      category: e.category,
      description: e.description,
      shoppingListId: shopping_list_id,
      createdAt: DateTime.to_iso8601(e.created_at),
      updatedAt: DateTime.to_iso8601(e.updated_at)
    }
  end

  # ------------------------------------------------------------------ Parsing & Validation

  defp parse_expense(%{
         "date" => raw_date,
         "amount" => raw_amount,
         "currency" => currency,
         "category" => category
       } = params)
       when is_binary(currency) and is_binary(category) do
    spent_time = Map.get(params, "spentTime")
    description = Map.get(params, "description")

    cond do
      not (is_nil(spent_time) or is_binary(spent_time)) ->
        {:error, :bad_request, "key \"spentTime\" must be a string or null"}

      not (is_nil(description) or is_binary(description)) ->
        {:error, :bad_request, "key \"description\" must be a string or null"}

      true ->
        with {:ok, date} <- parse_date(raw_date),
             {:ok, amount} <- parse_amount(raw_amount) do
          {:ok,
           %{
             date: date,
             spent_time: spent_time,
             amount: amount,
             currency: currency,
             category: category,
             description: description
           }}
        end
    end
  end

  defp parse_expense(_), do: {:error, :bad_request, "invalid expense payload"}

  defp merge_patch(%Expense{} = existing, params) do
    date =
      case Map.fetch(params, "date") do
        :error -> {:ok, existing.date}
        {:ok, nil} -> {:ok, existing.date}
        {:ok, raw} -> parse_date(raw)
      end

    spent_time =
      case Map.fetch(params, "spentTime") do
        :error -> {:ok, existing.spent_time}
        {:ok, nil} -> {:ok, nil}
        {:ok, s} when is_binary(s) -> {:ok, s}
        _ -> {:error, :bad_request, "key \"spentTime\" must be a string or null"}
      end

    amount =
      case Map.fetch(params, "amount") do
        :error -> {:ok, existing.amount}
        {:ok, nil} -> {:ok, existing.amount}
        {:ok, raw} -> parse_amount(raw)
      end

    currency =
      case Map.fetch(params, "currency") do
        :error -> {:ok, existing.currency}
        {:ok, nil} -> {:ok, existing.currency}
        {:ok, s} when is_binary(s) -> {:ok, s}
        _ -> {:error, :bad_request, "key \"currency\" must be a string"}
      end

    category =
      case Map.fetch(params, "category") do
        :error -> {:ok, existing.category}
        {:ok, nil} -> {:ok, existing.category}
        {:ok, s} when is_binary(s) -> {:ok, s}
        _ -> {:error, :bad_request, "key \"category\" must be a string"}
      end

    description =
      case Map.fetch(params, "description") do
        :error -> {:ok, existing.description}
        {:ok, nil} -> {:ok, nil}
        {:ok, s} when is_binary(s) -> {:ok, s}
        _ -> {:error, :bad_request, "key \"description\" must be a string or null"}
      end

    with {:ok, d} <- date,
         {:ok, st} <- spent_time,
         {:ok, a} <- amount,
         {:ok, c} <- currency,
         {:ok, cat} <- category,
         {:ok, desc} <- description do
      {:ok, %{date: d, spent_time: st, amount: a, currency: c, category: cat, description: desc}}
    end
  end

  defp validate_expense(today, req) do
    max_amount = Decimal.new("1000000000000")

    spent_time_check =
      case Validation.normalize_optional(req.spent_time) do
        nil ->
          nil

        t ->
          Validation.check(
            Regex.match?(~r/^([01][0-9]|2[0-3]):[0-5][0-9]$/, t),
            "spentTime",
            "Use HH:MM in 24-hour format (00:00–23:59)"
          )
      end

    Validation.run_checks([
      Validation.check(
        Decimal.compare(req.amount, 0) == :gt and Decimal.compare(req.amount, max_amount) != :gt,
        "amount",
        "Must be more than 0 and at most 1,000,000,000,000"
      ),
      Validation.check(JsonNumber.max_scale?(req.amount, 2), "amount", "Use at most 2 decimal places"),
      Validation.currency_code("currency", req.currency),
      Validation.one_of("category", @categories, req.category),
      Validation.not_future(today, "date", req.date),
      spent_time_check,
      Validation.optional_text("description", 120, req.description)
    ])
  end

  defp parse_date(raw) do
    case Validation.parse_iso_date(raw) do
      {:ok, day} -> {:ok, day}
      :error -> {:error, :bad_request, "key \"date\" must be a YYYY-MM-DD date"}
    end
  end

  defp parse_amount(raw) when is_number(raw), do: JsonNumber.parse(raw)
  defp parse_amount(_), do: {:error, :bad_request, "key \"amount\" must be a number"}

  defp expense_not_found, do: {:error, 404, "EXPENSE_NOT_FOUND", "No expense with this id."}
end
