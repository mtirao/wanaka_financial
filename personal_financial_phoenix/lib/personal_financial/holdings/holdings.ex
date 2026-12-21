defmodule PersonalFinancial.Holdings do
  @moduledoc """
  Assets, liabilities ("holdings"), and their dated valuation histories,
  matching `HoldingController.hs` and `HoldingDTO.hs`.
  """
  import Ecto.Query

  alias PersonalFinancial.Holdings.{Asset, Valuation}
  alias PersonalFinancial.{Events, JsonNumber, Repo, Validation}

  @kinds ~w(asset liability)
  @owned_categories ~w(cash bank_account equity crypto retirement real_estate vehicle other)
  @debt_categories ~w(mortgage car_loan personal_loan credit_card student_loan other_debt)

  def kinds, do: @kinds
  def categories_for("asset"), do: @owned_categories
  def categories_for("liability"), do: @debt_categories
  def categories_for(_), do: []

  # ------------------------------------------------------------------ Queries

  def list_asset_rows(user_id, kind \\ nil) do
    base = from a in Asset, where: a.user_id == ^user_id, order_by: [asc: a.created_at]

    query =
      case kind do
        nil -> base
        k -> from a in base, where: a.kind == ^k
      end

    Repo.all(query)
  end

  def list_valuation_rows_of_user(user_id) do
    from(v in Valuation,
      join: a in Asset,
      on: a.id == v.asset_id,
      where: a.user_id == ^user_id,
      order_by: [desc: v.valued_at, desc: v.created_at]
    )
    |> Repo.all()
  end

  def list_valuation_rows_of_asset(asset_id) do
    from(v in Valuation,
      where: v.asset_id == ^asset_id,
      order_by: [desc: v.valued_at, desc: v.created_at]
    )
    |> Repo.all()
  end

  def get_asset_row(user_id, asset_id) do
    Repo.one(from a in Asset, where: a.user_id == ^user_id and a.id == ^asset_id)
  end

  # ------------------------------------------------------------------ Assets API

  def list_assets(user_id, kind \\ nil) do
    assets = list_asset_rows(user_id, kind)
    vals = list_valuation_rows_of_user(user_id)
    by_asset = Enum.group_by(vals, & &1.asset_id)
    Enum.map(assets, fn a -> to_asset_dto(a, Map.get(by_asset, a.id, [])) end)
  end

  def get_asset(user_id, asset_id) do
    with {:ok, asset} <- require_asset(user_id, asset_id) do
      {:ok, to_asset_dto(asset, list_valuation_rows_of_asset(asset.id))}
    end
  end

  def create_asset(user_id, params, today \\ Date.utc_today()) do
    with {:ok, req} <- parse_create_asset(params),
         :ok <- validate_create_asset(today, req) do
      now = DateTime.utc_now()
      aid = Ecto.UUID.generate()
      vid = Ecto.UUID.generate()

      asset = %Asset{
        id: aid,
        user_id: user_id,
        kind: req.kind,
        name: String.trim(req.name),
        category: req.category,
        currency: req.currency,
        notes: Validation.normalize_optional(req.notes),
        quantity: req.quantity,
        created_at: now,
        updated_at: now
      }

      valuation = %Valuation{
        id: vid,
        asset_id: aid,
        value: req.value,
        valued_at: req.valued_at,
        note: nil,
        created_at: now
      }

      {:ok, {saved_asset, saved_val}} =
        Repo.transaction(fn ->
          a = Repo.insert!(asset)
          v = Repo.insert!(valuation)
          {a, v}
        end)

      Events.broadcast(user_id, :holdings_changed)
      {:ok, to_asset_dto(saved_asset, [saved_val])}
    end
  end

  def update_asset(user_id, asset_id, params) do
    with {:ok, existing} <- require_asset(user_id, asset_id),
         {:ok, req} <- parse_update_asset(params),
         :ok <- validate_update_asset(existing.kind, req) do
      now = DateTime.utc_now()
      clean_name = String.trim(req.name)
      clean_notes = Validation.normalize_optional(req.notes)

      {count, rows} =
        from(a in Asset, where: a.user_id == ^user_id and a.id == ^asset_id, select: a)
        |> Repo.update_all(
          set: [
            name: clean_name,
            category: req.category,
            notes: clean_notes,
            quantity: req.quantity,
            updated_at: now
          ]
        )

      case {count, rows} do
        {0, _} ->
          asset_not_found()

        {_, [updated | _]} ->
          Events.broadcast(user_id, :holdings_changed)
          {:ok, to_asset_dto(updated, list_valuation_rows_of_asset(asset_id))}
      end
    end
  end

  def patch_asset(user_id, asset_id, params) when is_map(params) do
    with {:ok, existing} <- require_asset(user_id, asset_id),
         {:ok, merged} <- merge_patch_asset(existing, params),
         :ok <- validate_update_asset(existing.kind, merged) do
      now = DateTime.utc_now()

      {count, rows} =
        from(a in Asset, where: a.user_id == ^user_id and a.id == ^asset_id, select: a)
        |> Repo.update_all(
          set: [
            name: String.trim(merged.name),
            category: merged.category,
            notes: Validation.normalize_optional(merged.notes),
            quantity: merged.quantity,
            updated_at: now
          ]
        )

      case {count, rows} do
        {0, _} ->
          asset_not_found()

        {_, [updated | _]} ->
          Events.broadcast(user_id, :holdings_changed)
          {:ok, to_asset_dto(updated, list_valuation_rows_of_asset(asset_id))}
      end
    end
  end

  def patch_asset(_user_id, _asset_id, _), do: {:error, :bad_request, "expected a JSON object"}

  def delete_asset(user_id, asset_id) do
    case from(a in Asset, where: a.user_id == ^user_id and a.id == ^asset_id) |> Repo.delete_all() do
      {0, _} ->
        asset_not_found()

      {_, _} ->
        Events.broadcast(user_id, :holdings_changed)
        :ok
    end
  end

  # ------------------------------------------------------------------ Valuations API

  def list_valuations(user_id, asset_id) do
    with {:ok, _asset} <- require_asset(user_id, asset_id) do
      {:ok, Enum.map(list_valuation_rows_of_asset(asset_id), &to_valuation_dto/1)}
    end
  end

  def list_all_valuations(user_id) do
    Enum.map(list_valuation_rows_of_user(user_id), &to_valuation_dto/1)
  end

  def create_valuation(user_id, asset_id, params, today \\ Date.utc_today()) do
    with {:ok, _asset} <- require_asset(user_id, asset_id),
         {:ok, req} <- parse_valuation(params),
         :ok <- validate_valuation(today, req) do
      now = DateTime.utc_now()

      saved =
        %Valuation{
          id: Ecto.UUID.generate(),
          asset_id: asset_id,
          value: req.value,
          valued_at: req.valued_at,
          note: Validation.normalize_optional(req.note),
          created_at: now
        }
        |> Repo.insert!()

      Events.broadcast(user_id, :holdings_changed)
      {:ok, to_valuation_dto(saved)}
    end
  end

  def get_valuation(user_id, asset_id, valuation_id) do
    with {:ok, _asset} <- require_asset(user_id, asset_id),
         {:ok, val} <- require_valuation(asset_id, valuation_id) do
      {:ok, to_valuation_dto(val)}
    end
  end

  def update_valuation(user_id, asset_id, valuation_id, params, today \\ Date.utc_today()) do
    with {:ok, _asset} <- require_asset(user_id, asset_id),
         {:ok, req} <- parse_valuation(params),
         :ok <- validate_valuation(today, req) do
      {count, rows} =
        from(v in Valuation, where: v.asset_id == ^asset_id and v.id == ^valuation_id, select: v)
        |> Repo.update_all(
          set: [
            value: req.value,
            valued_at: req.valued_at,
            note: Validation.normalize_optional(req.note)
          ]
        )

      case {count, rows} do
        {0, _} ->
          valuation_not_found()

        {_, [updated | _]} ->
          Events.broadcast(user_id, :holdings_changed)
          {:ok, to_valuation_dto(updated)}
      end
    end
  end

  def patch_valuation(user_id, asset_id, valuation_id, params, today \\ Date.utc_today())

  def patch_valuation(user_id, asset_id, valuation_id, params, today)
      when is_map(params) do
    with {:ok, _asset} <- require_asset(user_id, asset_id),
         {:ok, existing} <- require_valuation(asset_id, valuation_id),
         {:ok, merged} <- merge_patch_valuation(existing, params),
         :ok <- validate_valuation(today, merged) do
      {count, rows} =
        from(v in Valuation, where: v.asset_id == ^asset_id and v.id == ^valuation_id, select: v)
        |> Repo.update_all(
          set: [
            value: merged.value,
            valued_at: merged.valued_at,
            note: Validation.normalize_optional(merged.note)
          ]
        )

      case {count, rows} do
        {0, _} ->
          valuation_not_found()

        {_, [updated | _]} ->
          Events.broadcast(user_id, :holdings_changed)
          {:ok, to_valuation_dto(updated)}
      end
    end
  end

  def patch_valuation(_user_id, _asset_id, _valuation_id, _, _),
    do: {:error, :bad_request, "expected a JSON object"}

  def delete_valuation(user_id, asset_id, valuation_id) do
    with {:ok, _asset} <- require_asset(user_id, asset_id) do
      result =
        Repo.transaction(fn ->
          # Lock all valuations for this asset to make the "keep >= 1" check atomic
          ids =
            from(v in Valuation, where: v.asset_id == ^asset_id, select: v.id, lock: "FOR UPDATE")
            |> Repo.all()

          cond do
            valuation_id not in ids ->
              Repo.rollback(:not_found)

            length(ids) <= 1 ->
              Repo.rollback(:last_valuation)

            true ->
              from(v in Valuation, where: v.asset_id == ^asset_id and v.id == ^valuation_id)
              |> Repo.delete_all()

              :deleted
          end
        end)

      case result do
        {:ok, :deleted} ->
          Events.broadcast(user_id, :holdings_changed)
          :ok

        {:error, :not_found} ->
          valuation_not_found()

        {:error, :last_valuation} ->
          {:error, 409, "LAST_VALUATION", "An item must keep at least one value; delete the item instead."}
      end
    end
  end

  # ------------------------------------------------------------------ DTOs

  def to_asset_dto(%Asset{} = a, valuations) do
    sorted =
      Enum.sort(valuations, fn v1, v2 ->
        case Date.compare(v1.valued_at, v2.valued_at) do
          :gt -> true
          :lt -> false
          :eq -> DateTime.compare(v1.created_at, v2.created_at) != :lt
        end
      end)

    {current_val, current_date, prev_val} =
      case sorted do
        [first, second | _] -> {first.value, first.valued_at, second.value}
        [first] -> {first.value, first.valued_at, nil}
        [] -> {Decimal.new(0), DateTime.to_date(a.created_at), nil}
      end

    %{
      id: a.id,
      kind: a.kind,
      name: a.name,
      category: a.category,
      currency: a.currency,
      notes: a.notes,
      quantity: JsonNumber.encode(a.quantity),
      createdAt: DateTime.to_iso8601(a.created_at),
      updatedAt: DateTime.to_iso8601(a.updated_at),
      currentValue: JsonNumber.encode(current_val),
      currentValueDate: Date.to_iso8601(current_date),
      previousValue: JsonNumber.encode(prev_val)
    }
  end

  def to_valuation_dto(%Valuation{} = v) do
    %{
      id: v.id,
      assetId: v.asset_id,
      value: JsonNumber.encode(v.value),
      valuedAt: Date.to_iso8601(v.valued_at),
      note: v.note,
      createdAt: DateTime.to_iso8601(v.created_at)
    }
  end

  # ------------------------------------------------------------------ Parsing & Validation

  defp parse_create_asset(%{
         "kind" => kind,
         "name" => name,
         "category" => category,
         "currency" => currency,
         "value" => raw_val,
         "valuedAt" => raw_date
       } = params)
       when is_binary(kind) and is_binary(name) and is_binary(category) and is_binary(currency) do
    notes = Map.get(params, "notes")

    cond do
      kind not in @kinds ->
        {:error, :bad_request, "kind must be \"asset\" or \"liability\""}

      not (is_nil(notes) or is_binary(notes)) ->
        {:error, :bad_request, "key \"notes\" must be a string or null"}

      true ->
        with {:ok, value} <- parse_number_field(raw_val, "value"),
             {:ok, valued_at} <- parse_date_field(raw_date, "valuedAt"),
             {:ok, quantity} <- parse_optional_number(Map.get(params, "quantity"), "quantity") do
          {:ok,
           %{
             kind: kind,
             name: name,
             category: category,
             currency: currency,
             notes: notes,
             quantity: quantity,
             value: value,
             valued_at: valued_at
           }}
        end
    end
  end

  defp parse_create_asset(_), do: {:error, :bad_request, "invalid asset create payload"}

  defp parse_update_asset(%{"name" => name, "category" => category} = params)
       when is_binary(name) and is_binary(category) do
    notes = Map.get(params, "notes")

    if not (is_nil(notes) or is_binary(notes)) do
      {:error, :bad_request, "key \"notes\" must be a string or null"}
    else
      with {:ok, quantity} <- parse_optional_number(Map.get(params, "quantity"), "quantity") do
        {:ok, %{name: name, category: category, notes: notes, quantity: quantity}}
      end
    end
  end

  defp parse_update_asset(_), do: {:error, :bad_request, "invalid asset update payload"}

  defp merge_patch_asset(%Asset{} = existing, params) do
    name =
      case Map.fetch(params, "name") do
        :error -> {:ok, existing.name}
        {:ok, nil} -> {:ok, existing.name}
        {:ok, s} when is_binary(s) -> {:ok, s}
        _ -> {:error, :bad_request, "key \"name\" must be a string"}
      end

    category =
      case Map.fetch(params, "category") do
        :error -> {:ok, existing.category}
        {:ok, nil} -> {:ok, existing.category}
        {:ok, s} when is_binary(s) -> {:ok, s}
        _ -> {:error, :bad_request, "key \"category\" must be a string"}
      end

    notes =
      case Map.fetch(params, "notes") do
        :error -> {:ok, existing.notes}
        {:ok, nil} -> {:ok, nil}
        {:ok, s} when is_binary(s) -> {:ok, s}
        _ -> {:error, :bad_request, "key \"notes\" must be a string or null"}
      end

    with {:ok, n} <- name,
         {:ok, cat} <- category,
         {:ok, nts} <- notes do
      default_qty = if cat == "equity", do: existing.quantity, else: nil

      qty =
        case Map.fetch(params, "quantity") do
          :error -> {:ok, default_qty}
          {:ok, nil} -> {:ok, nil}
          {:ok, raw} -> parse_number_field(raw, "quantity")
        end

      with {:ok, q} <- qty do
        {:ok, %{name: n, category: cat, notes: nts, quantity: q}}
      end
    end
  end

  defp parse_valuation(%{"value" => raw_val, "valuedAt" => raw_date} = params) do
    note = Map.get(params, "note")

    if not (is_nil(note) or is_binary(note)) do
      {:error, :bad_request, "key \"note\" must be a string or null"}
    else
      with {:ok, value} <- parse_number_field(raw_val, "value"),
           {:ok, valued_at} <- parse_date_field(raw_date, "valuedAt") do
        {:ok, %{value: value, valued_at: valued_at, note: note}}
      end
    end
  end

  defp parse_valuation(_), do: {:error, :bad_request, "invalid valuation payload"}

  defp merge_patch_valuation(%Valuation{} = existing, params) do
    value =
      case Map.fetch(params, "value") do
        :error -> {:ok, existing.value}
        {:ok, nil} -> {:ok, existing.value}
        {:ok, raw} -> parse_number_field(raw, "value")
      end

    valued_at =
      case Map.fetch(params, "valuedAt") do
        :error -> {:ok, existing.valued_at}
        {:ok, nil} -> {:ok, existing.valued_at}
        {:ok, raw} -> parse_date_field(raw, "valuedAt")
      end

    note =
      case Map.fetch(params, "note") do
        :error -> {:ok, existing.note}
        {:ok, nil} -> {:ok, nil}
        {:ok, s} when is_binary(s) -> {:ok, s}
        _ -> {:error, :bad_request, "key \"note\" must be a string or null"}
      end

    with {:ok, v} <- value,
         {:ok, d} <- valued_at,
         {:ok, n} <- note do
      {:ok, %{value: v, valued_at: d, note: n}}
    end
  end

  defp validate_create_asset(today, req) do
    checks =
      [
        Validation.require_text("name", 80, req.name),
        Validation.one_of("category", categories_for(req.kind), req.category),
        Validation.currency_code("currency", req.currency),
        Validation.optional_text("notes", 500, req.notes)
      ] ++
        quantity_checks(req.category, req.quantity) ++
        valuation_checks(today, req.value, req.valued_at, nil)

    Validation.run_checks(checks)
  end

  defp validate_update_asset(kind, req) do
    checks =
      [
        Validation.require_text("name", 80, req.name),
        Validation.one_of("category", categories_for(kind), req.category),
        Validation.optional_text("notes", 500, req.notes)
      ] ++ quantity_checks(req.category, req.quantity)

    Validation.run_checks(checks)
  end

  defp validate_valuation(today, req) do
    Validation.run_checks(valuation_checks(today, req.value, req.valued_at, req.note))
  end

  defp valuation_checks(today, value, valued_at, note) do
    Validation.money_checks("value", value) ++
      [
        Validation.not_future(today, "valuedAt", valued_at),
        Validation.optional_text("note", 500, note)
      ]
  end

  defp quantity_checks(_cat, nil), do: []

  defp quantity_checks(cat, %Decimal{} = q) do
    max_q = Decimal.new("1000000000000")

    [
      Validation.check(cat == "equity", "quantity", "Quantity is only supported for equity assets"),
      Validation.check(
        Decimal.compare(q, 0) == :gt and Decimal.compare(q, max_q) != :gt,
        "quantity",
        "Must be greater than 0 and at most 1,000,000,000,000"
      ),
      Validation.check(JsonNumber.max_scale?(q, 6), "quantity", "Use at most 6 decimal places")
    ]
  end

  defp parse_number_field(raw, _field) when is_number(raw) do
    JsonNumber.parse(raw)
  end

  defp parse_number_field(_raw, field) do
    {:error, :bad_request, "key #{inspect(field)} must be a number"}
  end

  defp parse_optional_number(nil, _field), do: {:ok, nil}
  defp parse_optional_number(raw, field), do: parse_number_field(raw, field)

  defp parse_date_field(raw, field) do
    case Validation.parse_iso_date(raw) do
      {:ok, day} -> {:ok, day}
      :error -> {:error, :bad_request, "key #{inspect(field)} must be a YYYY-MM-DD date"}
    end
  end

  defp require_asset(user_id, asset_id) do
    case get_asset_row(user_id, asset_id) do
      nil -> asset_not_found()
      asset -> {:ok, asset}
    end
  end

  defp require_valuation(asset_id, valuation_id) do
    case Repo.one(from v in Valuation, where: v.asset_id == ^asset_id and v.id == ^valuation_id) do
      nil -> valuation_not_found()
      val -> {:ok, val}
    end
  end

  defp asset_not_found, do: {:error, 404, "ASSET_NOT_FOUND", "No asset or debt with this id."}

  defp valuation_not_found,
    do: {:error, 404, "VALUATION_NOT_FOUND", "No valuation with this id for this item."}
end
