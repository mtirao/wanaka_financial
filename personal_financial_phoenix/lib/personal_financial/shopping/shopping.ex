defmodule PersonalFinancial.Shopping do
  @moduledoc """
  Stores, reusable products, shopping lists, list items, list completion
  (creating/syncing a linked Expense), and cross-store price comparison,
  matching `ShoppingController.hs`.
  """
  import Ecto.Query

  alias PersonalFinancial.Expenses
  alias PersonalFinancial.Expenses.Expense
  alias PersonalFinancial.Fx.Cache, as: FxCache
  alias PersonalFinancial.{Events, JsonNumber, Repo, Validation}
  alias PersonalFinancial.Shopping.{Pricing, Product, ShoppingList, ShoppingListItem, Store}

  @units ~w(unit kg g lb oz)
  @statuses ~w(open completed)

  def units, do: @units
  def statuses, do: @statuses

  # ------------------------------------------------------------------ Export / Helpers

  def export_data(user_id) do
    stores = list_store_rows(user_id)
    products = list_product_rows(user_id)
    lists = list_shopping_list_rows(user_id, nil, nil, nil, nil)
    items = list_items_of_user(user_id)

    store_dtos = Enum.map(stores, &to_store_dto/1)
    store_map = Map.new(store_dtos, &{&1.id, &1})
    product_dtos = Enum.map(products, &to_product_dto/1)
    product_map = Map.new(product_dtos, &{&1.id, &1})
    items_by_list = Enum.group_by(items, & &1.shopping_list_id)

    list_details =
      for lst <- lists,
          st = Map.get(store_map, lst.store_id),
          not is_nil(st) do
        raw_items = Map.get(items_by_list, lst.id, [])

        item_dtos =
          for i <- raw_items,
              prod = Map.get(product_map, i.product_id),
              not is_nil(prod) do
            to_item_dto(prod, i)
          end

        to_list_detail_dto(st, lst, item_dtos, raw_items)
      end

    %{stores: store_dtos, products: product_dtos, lists: list_details}
  end

  # ------------------------------------------------------------------ Stores

  def list_store_rows(user_id) do
    Repo.all(from s in Store, where: s.user_id == ^user_id, order_by: [asc: s.name])
  end

  def list_stores(user_id), do: Enum.map(list_store_rows(user_id), &to_store_dto/1)

  def get_store(user_id, store_id) do
    with {:ok, st} <- require_store(user_id, store_id) do
      {:ok, to_store_dto(st)}
    end
  end

  def create_store(user_id, params) do
    with {:ok, req} <- parse_store(params),
         :ok <- validate_store(req) do
      now = DateTime.utc_now()

      saved =
        %Store{
          id: Ecto.UUID.generate(),
          user_id: user_id,
          name: String.trim(req.name),
          address: Validation.normalize_optional(req.address),
          latitude: req.latitude,
          longitude: req.longitude,
          created_at: now,
          updated_at: now
        }
        |> Repo.insert!()

      Events.broadcast(user_id, :shopping_changed)
      {:ok, to_store_dto(saved)}
    end
  end

  def update_store(user_id, store_id, params) do
    with {:ok, _existing} <- require_store(user_id, store_id),
         {:ok, req} <- parse_store(params),
         :ok <- validate_store(req) do
      now = DateTime.utc_now()

      {count, rows} =
        from(s in Store, where: s.user_id == ^user_id and s.id == ^store_id, select: s)
        |> Repo.update_all(
          set: [
            name: String.trim(req.name),
            address: Validation.normalize_optional(req.address),
            latitude: req.latitude,
            longitude: req.longitude,
            updated_at: now
          ]
        )

      case {count, rows} do
        {0, _} ->
          store_not_found()

        {_, [updated | _]} ->
          Events.broadcast(user_id, :shopping_changed)
          {:ok, to_store_dto(updated)}
      end
    end
  end

  def patch_store(user_id, store_id, params) when is_map(params) do
    with {:ok, existing} <- require_store(user_id, store_id),
         {:ok, merged} <- merge_patch_store(existing, params),
         :ok <- validate_store(merged) do
      now = DateTime.utc_now()

      {count, rows} =
        from(s in Store, where: s.user_id == ^user_id and s.id == ^store_id, select: s)
        |> Repo.update_all(
          set: [
            name: String.trim(merged.name),
            address: Validation.normalize_optional(merged.address),
            latitude: merged.latitude,
            longitude: merged.longitude,
            updated_at: now
          ]
        )

      case {count, rows} do
        {0, _} ->
          store_not_found()

        {_, [updated | _]} ->
          Events.broadcast(user_id, :shopping_changed)
          {:ok, to_store_dto(updated)}
      end
    end
  end

  def patch_store(_user_id, _store_id, _), do: {:error, :bad_request, "expected a JSON object"}

  def delete_store(user_id, store_id) do
    case require_store(user_id, store_id) do
      {:error, _, _, _} = err ->
        err

      {:ok, store} ->
        changeset =
          store
          |> Ecto.Changeset.change()
          |> Ecto.Changeset.foreign_key_constraint(:id, name: :shopping_lists_store_id_fkey)

        case Repo.delete(changeset) do
          {:ok, _} ->
            Events.broadcast(user_id, :shopping_changed)
            :ok

          {:error, %Ecto.Changeset{errors: [id: _]}} ->
            {:error, 409, "STORE_IN_USE", "This store is used by one or more shopping lists."}

          {:error, other} ->
            {:error, other}
        end
    end
  end

  # ------------------------------------------------------------------ Products

  def list_product_rows(user_id) do
    Repo.all(from p in Product, where: p.user_id == ^user_id, order_by: [asc: p.name])
  end

  def list_products(user_id, raw_query \\ nil) do
    q = (raw_query || "") |> String.trim() |> String.downcase()

    list_product_rows(user_id)
    |> Enum.filter(fn p ->
      q == "" or
        String.contains?(String.downcase(p.name), q) or
        (is_binary(p.brand) and String.contains?(String.downcase(p.brand), q)) or
        (is_binary(p.presentation) and String.contains?(String.downcase(p.presentation), q))
    end)
    |> Enum.map(&to_product_dto/1)
  end

  def get_product(user_id, product_id) do
    with {:ok, p} <- require_product(user_id, product_id) do
      {:ok, to_product_dto(p)}
    end
  end

  def create_product(user_id, params) do
    with {:ok, req} <- parse_product(params),
         :ok <- validate_product(req) do
      now = DateTime.utc_now()

      changeset =
        %Product{}
        |> Ecto.Changeset.change(%{
          id: Ecto.UUID.generate(),
          user_id: user_id,
          name: String.trim(req.name),
          brand: Validation.normalize_optional(req.brand),
          presentation: Validation.normalize_optional(req.presentation),
          default_unit: req.default_unit,
          created_at: now,
          updated_at: now
        })
        |> Ecto.Changeset.unique_constraint(:name, name: :products_user_identity_key)

      case Repo.insert(changeset) do
        {:ok, saved} ->
          Events.broadcast(user_id, :shopping_changed)
          {:ok, to_product_dto(saved)}

        {:error, %Ecto.Changeset{errors: [name: _]}} ->
          {:error, 409, "PRODUCT_ALREADY_EXISTS",
           "A product with the same name, brand, and presentation already exists."}

        {:error, other} ->
          {:error, other}
      end
    end
  end

  def update_product(user_id, product_id, params) do
    with {:ok, existing} <- require_product(user_id, product_id),
         {:ok, req} <- parse_product(params),
         :ok <- validate_product(req) do
      do_update_product(existing, req)
    end
  end

  def patch_product(user_id, product_id, params) when is_map(params) do
    with {:ok, existing} <- require_product(user_id, product_id),
         {:ok, merged} <- merge_patch_product(existing, params),
         :ok <- validate_product(merged) do
      do_update_product(existing, merged)
    end
  end

  def patch_product(_user_id, _product_id, _), do: {:error, :bad_request, "expected a JSON object"}

  defp do_update_product(existing, req) do
    now = DateTime.utc_now()

    changeset =
      existing
      |> Ecto.Changeset.change(%{
        name: String.trim(req.name),
        brand: Validation.normalize_optional(req.brand),
        presentation: Validation.normalize_optional(req.presentation),
        default_unit: req.default_unit,
        updated_at: now
      })
      |> Ecto.Changeset.unique_constraint(:name, name: :products_user_identity_key)

    case Repo.update(changeset) do
      {:ok, updated} ->
        Events.broadcast(existing.user_id, :shopping_changed)
        {:ok, to_product_dto(updated)}

      {:error, %Ecto.Changeset{errors: [name: _]}} ->
        {:error, 409, "PRODUCT_ALREADY_EXISTS",
         "A product with the same name, brand, and presentation already exists."}

      {:error, other} ->
        {:error, other}
    end
  end

  def delete_product(user_id, product_id) do
    case require_product(user_id, product_id) do
      {:error, _, _, _} = err ->
        err

      {:ok, product} ->
        changeset =
          product
          |> Ecto.Changeset.change()
          |> Ecto.Changeset.foreign_key_constraint(:id, name: :shopping_list_items_product_id_fkey)

        case Repo.delete(changeset) do
          {:ok, _} ->
            Events.broadcast(user_id, :shopping_changed)
            :ok

          {:error, %Ecto.Changeset{errors: [id: _]}} ->
            {:error, 409, "PRODUCT_IN_USE", "This product is used in one or more shopping lists."}

          {:error, other} ->
            {:error, other}
        end
    end
  end

  def product_prices(user_id, product_id, currency \\ "USD") do
    with {:ok, prod} <- require_product(user_id, product_id) do
      fx = FxCache.get_fx_rates(currency)

      rows =
        from(i in ShoppingListItem,
          join: l in ShoppingList,
          on: l.id == i.shopping_list_id,
          join: s in Store,
          on: s.id == l.store_id,
          where: l.user_id == ^user_id and i.product_id == ^product_id,
          select: {s, l, i}
        )
        |> Repo.all()

      {:ok, Pricing.compare_product_prices(currency, fx, to_product_dto(prod), rows)}
    end
  end

  # ------------------------------------------------------------------ Shopping Lists

  def list_shopping_list_rows(user_id, status, store_id, from_day, to_day) do
    base =
      from l in ShoppingList,
        where: l.user_id == ^user_id,
        order_by: [desc: l.shopping_date, desc: l.created_at]

    base = if status, do: from(l in base, where: l.status == ^status), else: base
    base = if store_id, do: from(l in base, where: l.store_id == ^store_id), else: base
    base = if from_day, do: from(l in base, where: l.shopping_date >= ^from_day), else: base
    base = if to_day, do: from(l in base, where: l.shopping_date <= ^to_day), else: base

    Repo.all(base)
  end

  def list_items_of_user(user_id) do
    from(i in ShoppingListItem,
      join: l in ShoppingList,
      on: l.id == i.shopping_list_id,
      where: l.user_id == ^user_id,
      order_by: [asc: i.position, asc: i.created_at]
    )
    |> Repo.all()
  end

  def list_items_of_list(list_id) do
    from(i in ShoppingListItem,
      where: i.shopping_list_id == ^list_id,
      order_by: [asc: i.position, asc: i.created_at]
    )
    |> Repo.all()
  end

  def list_shopping_lists(user_id, opts \\ %{}) do
    lists =
      list_shopping_list_rows(
        user_id,
        Map.get(opts, :status),
        Map.get(opts, :store_id),
        Map.get(opts, :from),
        Map.get(opts, :to)
      )

    store_map = list_store_rows(user_id) |> Map.new(&{&1.id, to_store_dto(&1)})
    items_by_list = list_items_of_user(user_id) |> Enum.group_by(& &1.shopping_list_id)

    for lst <- lists,
        st = Map.get(store_map, lst.store_id),
        not is_nil(st) do
      to_list_summary_dto(st, lst, Map.get(items_by_list, lst.id, []))
    end
  end

  def get_shopping_list(user_id, list_id) do
    with {:ok, lst} <- require_list(user_id, list_id) do
      load_list_detail(user_id, lst)
    end
  end

  def create_shopping_list(user_id, params) do
    with {:ok, req} <- parse_create_list(params),
         :ok <- validate_list(req.title, req.currency, req.category, req.notes),
         {:ok, st} <- require_store(user_id, req.store_id) do
      prod_map = list_product_rows(user_id) |> Map.new(&{&1.id, &1})
      now = DateTime.utc_now()
      lid = Ecto.UUID.generate()

      with {:ok, item_rows} <- build_initial_items(lid, req.items, prod_map, now) do
        lst = %ShoppingList{
          id: lid,
          user_id: user_id,
          store_id: st.id,
          title: Validation.normalize_optional(req.title),
          shopping_date: req.shopping_date,
          currency: req.currency,
          category: req.category,
          status: "open",
          expense_id: nil,
          notes: Validation.normalize_optional(req.notes),
          created_at: now,
          updated_at: now,
          completed_at: nil
        }

        {:ok, _} =
          Repo.transaction(fn ->
            Repo.insert!(lst)
            Enum.each(item_rows, &Repo.insert!/1)
          end)

        item_dtos =
          Enum.map(item_rows, fn i ->
            to_item_dto(to_product_dto(Map.fetch!(prod_map, i.product_id)), i)
          end)

        Events.broadcast(user_id, :shopping_changed)
        {:ok, to_list_detail_dto(to_store_dto(st), lst, item_dtos, item_rows)}
      end
    end
  end

  def update_shopping_list(user_id, list_id, params, today \\ Date.utc_today()) do
    with {:ok, existing} <- require_list(user_id, list_id),
         {:ok, req} <- parse_update_list(params),
         {:ok, st} <- require_store(user_id, req.store_id),
         :ok <- validate_list_with_status(existing.status, today, req) do
      do_update_shopping_list(user_id, list_id, st, req)
    end
  end

  def patch_shopping_list(user_id, list_id, params, today \\ Date.utc_today())

  def patch_shopping_list(user_id, list_id, params, today) when is_map(params) do
    with {:ok, existing} <- require_list(user_id, list_id),
         {:ok, merged} <- merge_patch_list(existing, params),
         {:ok, st} <- require_store(user_id, merged.store_id),
         :ok <- validate_list_with_status(existing.status, today, merged) do
      do_update_shopping_list(user_id, list_id, st, merged)
    end
  end

  def patch_shopping_list(_user_id, _list_id, _, _),
    do: {:error, :bad_request, "expected a JSON object"}

  defp do_update_shopping_list(user_id, list_id, st, req) do
    now = DateTime.utc_now()

    {count, rows} =
      from(l in ShoppingList, where: l.user_id == ^user_id and l.id == ^list_id, select: l)
      |> Repo.update_all(
        set: [
          store_id: st.id,
          title: Validation.normalize_optional(req.title),
          shopping_date: req.shopping_date,
          currency: req.currency,
          category: req.category,
          notes: Validation.normalize_optional(req.notes),
          updated_at: now
        ]
      )

    case {count, rows} do
      {0, _} ->
        list_not_found()

      {_, [updated | _]} ->
        sync_expense_if_completed(user_id, updated, st, now)
        Events.broadcast(user_id, :shopping_changed)
        if updated.status == "completed", do: Events.broadcast(user_id, :expenses_changed)
        load_list_detail(user_id, updated)
    end
  end

  def delete_shopping_list(user_id, list_id, delete_expense? \\ false) do
    case require_list(user_id, list_id) do
      {:error, _, _, _} = err ->
        err

      {:ok, lst} ->
        Repo.transaction(fn ->
          from(l in ShoppingList, where: l.user_id == ^user_id and l.id == ^list_id)
          |> Repo.delete_all()

          if delete_expense? and not is_nil(lst.expense_id) do
            from(e in Expense, where: e.user_id == ^user_id and e.id == ^lst.expense_id)
            |> Repo.delete_all()
          end
        end)

        Events.broadcast(user_id, :shopping_changed)
        if delete_expense? and not is_nil(lst.expense_id), do: Events.broadcast(user_id, :expenses_changed)
        :ok
    end
  end

  def complete_shopping_list(user_id, list_id, today \\ Date.utc_today()) do
    with {:ok, lst} <- require_list(user_id, list_id),
         {:ok, st} <- require_store(user_id, lst.store_id) do
      items = list_items_of_list(list_id)
      total = purchased_total(items)
      max_total = Decimal.new("1000000000000")

      checks = [
        Validation.not_future(today, "shoppingDate", lst.shopping_date),
        Validation.check(
          Decimal.compare(total, 0) == :gt and Decimal.compare(total, max_total) != :gt,
          "items",
          "Mark at least one item as purchased with a positive price before completing"
        )
      ]

      with :ok <- Validation.run_checks(checks) do
        now = DateTime.utc_now()
        {eid, updating?} = if lst.expense_id, do: {lst.expense_id, true}, else: {Ecto.UUID.generate(), false}
        desc = expense_description_for_list(st.name, lst.title)

        {:ok, updated} =
          Repo.transaction(fn ->
            if updating? do
              {cnt, _} =
                from(e in Expense, where: e.user_id == ^user_id and e.id == ^eid)
                |> Repo.update_all(
                  set: [
                    date: lst.shopping_date,
                    amount: total,
                    currency: lst.currency,
                    category: lst.category,
                    description: desc,
                    updated_at: now
                  ]
                )

              if cnt == 0 do
                Repo.insert!(%Expense{
                  id: eid,
                  user_id: user_id,
                  date: lst.shopping_date,
                  spent_time: nil,
                  amount: total,
                  currency: lst.currency,
                  category: lst.category,
                  description: desc,
                  created_at: now,
                  updated_at: now
                })
              end
            else
              Repo.insert!(%Expense{
                id: eid,
                user_id: user_id,
                date: lst.shopping_date,
                spent_time: nil,
                amount: total,
                currency: lst.currency,
                category: lst.category,
                description: desc,
                created_at: now,
                updated_at: now
              })
            end

            {_, [l | _]} =
              from(l in ShoppingList, where: l.user_id == ^user_id and l.id == ^list_id, select: l)
              |> Repo.update_all(
                set: [
                  status: "completed",
                  expense_id: eid,
                  completed_at: now,
                  updated_at: now
                ]
              )

            l
          end)

        Events.broadcast(user_id, :shopping_changed)
        Events.broadcast(user_id, :expenses_changed)
        Events.broadcast_shared_shopping(updated.share_token, :updated)
        load_list_detail(user_id, updated)
      end
    end
  end

  def reopen_shopping_list(user_id, list_id) do
    with {:ok, _lst} <- require_list(user_id, list_id) do
      now = DateTime.utc_now()

      {count, rows} =
        from(l in ShoppingList, where: l.user_id == ^user_id and l.id == ^list_id, select: l)
        |> Repo.update_all(set: [status: "open", completed_at: nil, updated_at: now])

      case {count, rows} do
        {0, _} ->
          list_not_found()

        {_, [updated | _]} ->
          Events.broadcast(user_id, :shopping_changed)
          Events.broadcast_shared_shopping(updated.share_token, :updated)
          load_list_detail(user_id, updated)
      end
    end
  end

  # ------------------------------------------------------------------ Sharing (Guest-Accessible Links)

  @share_token_regex ~r/\A[A-Za-z0-9_-]{16,64}\z/
  @allowed_shared_item_keys MapSet.new(["purchased", "unitPrice", "totalPrice"])

  @doc """
  Enables sharing for a user-owned shopping list (idempotently returning the
  existing token if already shared, or generating a 192-bit URL-safe token).
  """
  def share_shopping_list(user_id, list_id) do
    with {:ok, lst} <- require_list(user_id, list_id) do
      case lst.share_token do
        token when is_binary(token) and byte_size(token) >= 16 ->
          {:ok,
           %{
             shareToken: token,
             sharedAt: (lst.shared_at || lst.updated_at) |> DateTime.to_iso8601()
           }}

        _ ->
          now = DateTime.utc_now()
          token = generate_share_token()

          {count, rows} =
            from(l in ShoppingList, where: l.user_id == ^user_id and l.id == ^list_id, select: l)
            |> Repo.update_all(set: [share_token: token, shared_at: now, updated_at: now])

          case {count, rows} do
            {0, _} ->
              list_not_found()

            {_, [updated | _]} ->
              Events.broadcast(user_id, :shopping_changed)

              {:ok,
               %{
                 shareToken: updated.share_token,
                 sharedAt: DateTime.to_iso8601(updated.shared_at)
               }}
          end
      end
    end
  end

  @doc """
  Revokes an active share link for a user-owned shopping list. Any previously
  distributed link immediately returns 404.
  """
  def revoke_shopping_list_share(user_id, list_id) do
    with {:ok, lst} <- require_list(user_id, list_id) do
      now = DateTime.utc_now()

      from(l in ShoppingList, where: l.user_id == ^user_id and l.id == ^list_id)
      |> Repo.update_all(set: [share_token: nil, shared_at: nil, updated_at: now])

      Events.broadcast(user_id, :shopping_changed)
      Events.broadcast_shared_shopping(lst.share_token, :revoked)
      :ok
    end
  end

  @doc """
  Fetches a sanitized shopping list DTO for an unauthenticated guest holding
  a valid share token. Never leaks owner identity or linked expense IDs.
  """
  def get_shared_shopping_list(token) when is_binary(token) do
    with :ok <- validate_share_token(token),
         {:ok, lst} <- require_shared_list(token),
         {:ok, st} <- require_store(lst.user_id, lst.store_id) do
      raw_items = list_items_of_list(lst.id)
      prod_map = list_product_rows(lst.user_id) |> Map.new(&{&1.id, to_product_dto(&1)})

      item_dtos =
        for i <- raw_items,
            prod = Map.get(prod_map, i.product_id),
            not is_nil(prod) do
          to_shared_item_dto(prod, i)
        end

      {:ok, to_shared_list_dto(st, lst, item_dtos, raw_items)}
    end
  end

  def get_shared_shopping_list(_), do: shared_list_not_found()

  @doc """
  Restricted guest mutation on a shared shopping list item.
  Recipients may ONLY mark an item as purchased/unpurchased and update its
  unit/total price while the list is open.
  """
  def patch_shared_shopping_item(token, item_id, params)
      when is_binary(token) and is_binary(item_id) and is_map(params) do
    with :ok <- validate_share_token(token),
         {:ok, lst} <- require_shared_list(token),
         :ok <- ensure_shared_list_open(lst),
         {:ok, existing} <- require_item(lst.id, item_id),
         :ok <- ensure_allowed_shared_keys(params),
         {:ok, req} <- merge_shared_item_patch(existing, params),
         :ok <- validate_item(existing.quantity, req.unit_price, req.total_price, existing.notes) do
      {up, tp} = Pricing.resolve_item_prices(existing.quantity, req.unit_price, req.total_price)
      now = DateTime.utc_now()

      {count, rows} =
        from(i in ShoppingListItem, where: i.shopping_list_id == ^lst.id and i.id == ^existing.id, select: i)
        |> Repo.update_all(
          set: [
            unit_price: up,
            total_price: tp,
            purchased: req.purchased,
            updated_at: now
          ]
        )

      case {count, rows} do
        {0, _} ->
          item_not_found()

        {_, [saved | _]} ->
          {:ok, prod} = require_product(lst.user_id, existing.product_id)
          Events.broadcast(lst.user_id, :shopping_changed)
          Events.broadcast_shared_shopping(token, :updated)
          {:ok, to_shared_item_dto(to_product_dto(prod), saved)}
      end
    end
  end

  def patch_shared_shopping_item(_, _, _), do: {:error, :bad_request, "expected a JSON object"}

  defp generate_share_token do
    :crypto.strong_rand_bytes(24) |> Base.url_encode64(padding: false)
  end

  defp validate_share_token(token) do
    if Regex.match?(@share_token_regex, token), do: :ok, else: shared_list_not_found()
  end

  defp require_shared_list(token) do
    case Repo.one(from l in ShoppingList, where: l.share_token == ^token) do
      nil -> shared_list_not_found()
      l -> {:ok, l}
    end
  end

  defp ensure_shared_list_open(%ShoppingList{status: "open"}), do: :ok

  defp ensure_shared_list_open(_) do
    {:error, 409, "SHOPPING_LIST_COMPLETED",
     "This shopping list has already been completed and can no longer be edited."}
  end

  defp ensure_allowed_shared_keys(params) do
    disallowed =
      params
      |> Map.keys()
      |> Enum.reject(&MapSet.member?(@allowed_shared_item_keys, &1))

    if disallowed == [] do
      :ok
    else
      {:error, 403, "SHARED_ACTION_NOT_ALLOWED",
       "Shared recipients can only mark items as purchased and update prices."}
    end
  end

  defp merge_shared_item_patch(existing, params) do
    up_pair =
      case Map.fetch(params, "unitPrice") do
        :error -> :absent
        {:ok, v} -> with {:ok, n} <- parse_opt_number(v, "unitPrice"), do: {:present, n}
      end

    tp_pair =
      case Map.fetch(params, "totalPrice") do
        :error -> :absent
        {:ok, v} -> with {:ok, n} <- parse_opt_number(v, "totalPrice"), do: {:present, n}
      end

    purchased =
      case Map.fetch(params, "purchased") do
        :error -> {:ok, existing.purchased}
        {:ok, b} when is_boolean(b) -> {:ok, b}
        _ -> {:error, :bad_request, "key \"purchased\" must be a boolean"}
      end

    with {:ok, up_st} <- (if is_tuple(up_pair) and elem(up_pair, 0) == :error, do: up_pair, else: {:ok, up_pair}),
         {:ok, tp_st} <- (if is_tuple(tp_pair) and elem(tp_pair, 0) == :error, do: tp_pair, else: {:ok, tp_pair}),
         {:ok, pur} <- purchased do
      {final_up, final_tp} =
        case {up_st, tp_st} do
          {{:present, up}, :absent} -> {up, nil}
          {:absent, {:present, tp}} -> {nil, tp}
          {{:present, up}, {:present, tp}} -> {up, tp}
          {:absent, :absent} -> {existing.unit_price, existing.total_price}
        end

      {:ok, %{unit_price: final_up, total_price: final_tp, purchased: pur}}
    end
  end

  defp to_shared_item_dto(prod_dto, %ShoppingListItem{} = i) do
    %{
      id: i.id,
      product: %{
        name: prod_dto.name,
        brand: prod_dto.brand,
        presentation: prod_dto.presentation,
        defaultUnit: prod_dto.defaultUnit
      },
      unit: i.unit,
      quantity: JsonNumber.encode(i.quantity),
      unitPrice: JsonNumber.encode(i.unit_price),
      totalPrice: JsonNumber.encode(i.total_price),
      purchased: i.purchased,
      notes: i.notes,
      position: i.position
    }
  end

  defp to_shared_list_dto(%Store{} = st, %ShoppingList{} = l, item_dtos, raw_items) do
    %{
      shareToken: l.share_token,
      title: l.title,
      store: %{
        name: st.name,
        address: st.address,
        latitude: st.latitude,
        longitude: st.longitude
      },
      shoppingDate: Date.to_iso8601(l.shopping_date),
      currency: l.currency,
      category: l.category,
      status: l.status,
      notes: l.notes,
      itemCount: length(raw_items),
      purchasedCount: Enum.count(raw_items, & &1.purchased),
      totalAmount: JsonNumber.encode(purchased_total(raw_items)),
      items: item_dtos,
      sharedAt: l.shared_at && DateTime.to_iso8601(l.shared_at)
    }
  end

  defp shared_list_not_found,
    do: {:error, 404, "SHARED_SHOPPING_LIST_NOT_FOUND", "This shared shopping list link is invalid or has been revoked."}

  @doc """
  Duplicates an existing shopping list into a brand-new `open` list dated today
  (or optional `shoppingDate`), copying all items in order with `purchased: false`
  and cleared prices (unless `copyPrices: true`) so historical product price
  comparisons stay accurate.
  """
  def duplicate_shopping_list(user_id, list_id, params \\ %{}, today \\ Date.utc_today())

  def duplicate_shopping_list(user_id, list_id, params, today) when is_map(params) do
    with {:ok, source} <- require_list(user_id, list_id),
         {:ok, opts} <- parse_duplicate_list(source, params, today),
         :ok <- validate_list(opts.title, source.currency, source.category, source.notes),
         {:ok, st} <- require_store(user_id, opts.store_id) do
      source_items = list_items_of_list(source.id)
      prod_map = list_product_rows(user_id) |> Map.new(&{&1.id, &1})
      now = DateTime.utc_now()
      new_lid = Ecto.UUID.generate()

      new_list = %ShoppingList{
        id: new_lid,
        user_id: user_id,
        store_id: st.id,
        title: Validation.normalize_optional(opts.title),
        shopping_date: opts.shopping_date,
        currency: source.currency,
        category: source.category,
        status: "open",
        expense_id: nil,
        notes: source.notes,
        created_at: now,
        updated_at: now,
        completed_at: nil
      }

      new_items =
        source_items
        |> Enum.with_index()
        |> Enum.map(fn {it, idx} ->
          %ShoppingListItem{
            id: Ecto.UUID.generate(),
            shopping_list_id: new_lid,
            product_id: it.product_id,
            unit: it.unit,
            quantity: it.quantity,
            unit_price: if(opts.copy_prices, do: it.unit_price, else: nil),
            total_price: if(opts.copy_prices, do: it.total_price, else: nil),
            purchased: false,
            notes: it.notes,
            position: idx,
            created_at: now,
            updated_at: now
          }
        end)

      {:ok, _} =
        Repo.transaction(fn ->
          Repo.insert!(new_list)
          Enum.each(new_items, &Repo.insert!/1)
        end)

      item_dtos =
        for i <- new_items,
            prod = Map.get(prod_map, i.product_id),
            not is_nil(prod) do
          to_item_dto(to_product_dto(prod), i)
        end

      Events.broadcast(user_id, :shopping_changed)
      {:ok, to_list_detail_dto(to_store_dto(st), new_list, item_dtos, new_items)}
    end
  end

  def duplicate_shopping_list(_user_id, _list_id, _params, _today),
    do: {:error, :bad_request, "expected a JSON object"}

  defp parse_duplicate_list(source, params, today) do
    title_res =
      case Map.fetch(params, "title") do
        :error -> {:ok, default_duplicate_title(source.title)}
        {:ok, nil} -> {:ok, default_duplicate_title(source.title)}
        {:ok, s} when is_binary(s) -> {:ok, s}
        {:ok, _} -> {:error, :bad_request, "key \"title\" must be a string or null"}
      end

    date_res =
      case Map.fetch(params, "shoppingDate") do
        :error ->
          {:ok, today}

        {:ok, nil} ->
          {:ok, today}

        {:ok, raw} ->
          case Validation.parse_iso_date(raw) do
            {:ok, d} -> {:ok, d}
            :error -> {:error, :bad_request, "key \"shoppingDate\" must be a YYYY-MM-DD date"}
          end
      end

    store_res =
      case Map.fetch(params, "storeId") do
        :error ->
          {:ok, source.store_id}

        {:ok, nil} ->
          {:ok, source.store_id}

        {:ok, raw} ->
          case Validation.parse_uuid(raw) do
            {:ok, uuid} -> {:ok, uuid}
            _ -> {:error, :bad_request, "key \"storeId\" must be a UUID"}
          end
      end

    copy_prices_res =
      case Map.fetch(params, "copyPrices") do
        :error -> {:ok, false}
        {:ok, nil} -> {:ok, false}
        {:ok, b} when is_boolean(b) -> {:ok, b}
        {:ok, _} -> {:error, :bad_request, "key \"copyPrices\" must be a boolean"}
      end

    with {:ok, title} <- title_res,
         {:ok, shopping_date} <- date_res,
         {:ok, store_id} <- store_res,
         {:ok, copy_prices} <- copy_prices_res do
      {:ok, %{title: title, shopping_date: shopping_date, store_id: store_id, copy_prices: copy_prices}}
    end
  end

  defp default_duplicate_title(nil), do: nil

  defp default_duplicate_title(title) when is_binary(title) do
    trimmed = String.trim(title)

    cond do
      trimmed == "" ->
        nil

      String.ends_with?(trimmed, " (copy)") ->
        trimmed

      true ->
        suffix = " (copy)"
        max_base = 80 - String.length(suffix)
        String.slice(trimmed, 0, max_base) <> suffix
    end
  end

  # ------------------------------------------------------------------ Shopping List Items

  def create_item(user_id, list_id, params) do
    with {:ok, lst} <- require_list(user_id, list_id),
         {:ok, req} <- parse_create_item(params),
         {:ok, prod} <- require_product(user_id, req.product_id),
         :ok <- validate_item(req.quantity, req.unit_price, req.total_price, req.notes) do
      now = DateTime.utc_now()

      next_pos =
        from(i in ShoppingListItem, where: i.shopping_list_id == ^list_id, select: max(i.position))
        |> Repo.one()
        |> case do
          nil -> 0
          m -> m + 1
        end

      chosen_unit = req.unit || prod.default_unit || "unit"
      {up, tp} = Pricing.resolve_item_prices(req.quantity, req.unit_price, req.total_price)

      saved =
        %ShoppingListItem{
          id: Ecto.UUID.generate(),
          shopping_list_id: list_id,
          product_id: prod.id,
          unit: chosen_unit,
          quantity: req.quantity,
          unit_price: up,
          total_price: tp,
          purchased: req.purchased,
          notes: Validation.normalize_optional(req.notes),
          position: next_pos,
          created_at: now,
          updated_at: now
        }
        |> Repo.insert!()

      case require_store(user_id, lst.store_id) do
        {:ok, st} -> sync_expense_if_completed(user_id, lst, st, now)
        _ -> :ok
      end

      Events.broadcast(user_id, :shopping_changed)
      Events.broadcast_shared_shopping(lst.share_token, :updated)
      if lst.status == "completed", do: Events.broadcast(user_id, :expenses_changed)
      {:ok, to_item_dto(to_product_dto(prod), saved)}
    end
  end

  def update_item(user_id, list_id, item_id, params) do
    with {:ok, lst} <- require_list(user_id, list_id),
         {:ok, existing} <- require_item(list_id, item_id),
         {:ok, req} <- parse_update_item(params),
         :ok <- validate_item(req.quantity, req.unit_price, req.total_price, req.notes) do
      do_update_item(user_id, lst, existing, req)
    end
  end

  def patch_item(user_id, list_id, item_id, params) when is_map(params) do
    with {:ok, lst} <- require_list(user_id, list_id),
         {:ok, existing} <- require_item(list_id, item_id),
         {:ok, merged} <- merge_patch_item(existing, params),
         :ok <- validate_item(merged.quantity, merged.unit_price, merged.total_price, merged.notes) do
      do_update_item(user_id, lst, existing, merged)
    end
  end

  def patch_item(_user_id, _list_id, _item_id, _), do: {:error, :bad_request, "expected a JSON object"}

  defp do_update_item(user_id, lst, existing, req) do
    {up, tp} = Pricing.resolve_item_prices(req.quantity, req.unit_price, req.total_price)
    now = DateTime.utc_now()

    {count, rows} =
      from(i in ShoppingListItem, where: i.shopping_list_id == ^lst.id and i.id == ^existing.id, select: i)
      |> Repo.update_all(
        set: [
          unit: req.unit,
          quantity: req.quantity,
          unit_price: up,
          total_price: tp,
          purchased: req.purchased,
          notes: Validation.normalize_optional(req.notes),
          updated_at: now
        ]
      )

    case {count, rows} do
      {0, _} ->
        item_not_found()

      {_, [saved | _]} ->
        {:ok, prod} = require_product(user_id, existing.product_id)
        {:ok, st} = require_store(user_id, lst.store_id)
        sync_expense_if_completed(user_id, lst, st, now)
        Events.broadcast(user_id, :shopping_changed)
        Events.broadcast_shared_shopping(lst.share_token, :updated)
        if lst.status == "completed", do: Events.broadcast(user_id, :expenses_changed)
        {:ok, to_item_dto(to_product_dto(prod), saved)}
    end
  end

  def delete_item(user_id, list_id, item_id) do
    with {:ok, lst} <- require_list(user_id, list_id) do
      case from(i in ShoppingListItem, where: i.shopping_list_id == ^list_id and i.id == ^item_id) |> Repo.delete_all() do
        {0, _} ->
          item_not_found()

        {_, _} ->
          case require_store(user_id, lst.store_id) do
            {:ok, st} -> sync_expense_if_completed(user_id, lst, st, DateTime.utc_now())
            _ -> :ok
          end

          Events.broadcast(user_id, :shopping_changed)
          Events.broadcast_shared_shopping(lst.share_token, :updated)
          if lst.status == "completed", do: Events.broadcast(user_id, :expenses_changed)
          :ok
      end
    end
  end

  # ------------------------------------------------------------------ DTOs & Helpers

  def to_store_dto(%Store{} = s) do
    %{
      id: s.id,
      name: s.name,
      address: s.address,
      latitude: s.latitude,
      longitude: s.longitude,
      createdAt: DateTime.to_iso8601(s.created_at),
      updatedAt: DateTime.to_iso8601(s.updated_at)
    }
  end

  def to_product_dto(%Product{} = p) do
    %{
      id: p.id,
      name: p.name,
      brand: p.brand,
      presentation: p.presentation,
      defaultUnit: p.default_unit,
      createdAt: DateTime.to_iso8601(p.created_at),
      updatedAt: DateTime.to_iso8601(p.updated_at)
    }
  end

  def to_item_dto(prod_dto, %ShoppingListItem{} = i) do
    %{
      id: i.id,
      shoppingListId: i.shopping_list_id,
      product: prod_dto,
      unit: i.unit,
      quantity: JsonNumber.encode(i.quantity),
      unitPrice: JsonNumber.encode(i.unit_price),
      totalPrice: JsonNumber.encode(i.total_price),
      purchased: i.purchased,
      notes: i.notes,
      position: i.position,
      createdAt: DateTime.to_iso8601(i.created_at),
      updatedAt: DateTime.to_iso8601(i.updated_at)
    }
  end

  def to_list_summary_dto(store_dto, %ShoppingList{} = l, raw_items) do
    %{
      id: l.id,
      store: store_dto,
      title: l.title,
      shoppingDate: Date.to_iso8601(l.shopping_date),
      currency: l.currency,
      category: l.category,
      status: l.status,
      expenseId: l.expense_id,
      itemCount: length(raw_items),
      purchasedCount: Enum.count(raw_items, & &1.purchased),
      totalAmount: JsonNumber.encode(purchased_total(raw_items)),
      shareToken: l.share_token,
      sharedAt: l.shared_at && DateTime.to_iso8601(l.shared_at),
      createdAt: DateTime.to_iso8601(l.created_at),
      updatedAt: DateTime.to_iso8601(l.updated_at),
      completedAt: l.completed_at && DateTime.to_iso8601(l.completed_at)
    }
  end

  def to_list_detail_dto(store_dto, %ShoppingList{} = l, item_dtos, raw_items) do
    %{
      id: l.id,
      store: store_dto,
      title: l.title,
      shoppingDate: Date.to_iso8601(l.shopping_date),
      currency: l.currency,
      category: l.category,
      status: l.status,
      expenseId: l.expense_id,
      notes: l.notes,
      itemCount: length(raw_items),
      purchasedCount: Enum.count(raw_items, & &1.purchased),
      totalAmount: JsonNumber.encode(purchased_total(raw_items)),
      items: item_dtos,
      shareToken: l.share_token,
      sharedAt: l.shared_at && DateTime.to_iso8601(l.shared_at),
      createdAt: DateTime.to_iso8601(l.created_at),
      updatedAt: DateTime.to_iso8601(l.updated_at),
      completedAt: l.completed_at && DateTime.to_iso8601(l.completed_at)
    }
  end

  def expense_description_for_list(store_name, title) do
    raw =
      case Validation.normalize_optional(title) do
        nil -> store_name
        t -> "#{store_name} — #{t}"
      end

    String.slice(raw, 0, 120)
  end

  defp purchased_total(items) do
    items
    |> Enum.filter(& &1.purchased)
    |> Enum.reduce(Decimal.new(0), fn i, acc ->
      eff =
        cond do
          not is_nil(i.total_price) -> i.total_price
          not is_nil(i.unit_price) -> Pricing.round2_dec(Decimal.mult(i.unit_price, i.quantity))
          true -> Decimal.new(0)
        end

      Decimal.add(acc, eff)
    end)
    |> Pricing.round2_dec()
  end

  defp load_list_detail(user_id, lst) do
    with {:ok, st} <- require_store(user_id, lst.store_id) do
      raw_items = list_items_of_list(lst.id)
      prod_map = list_product_rows(user_id) |> Map.new(&{&1.id, to_product_dto(&1)})

      item_dtos =
        for i <- raw_items,
            prod = Map.get(prod_map, i.product_id),
            not is_nil(prod) do
          to_item_dto(prod, i)
        end

      {:ok, to_list_detail_dto(to_store_dto(st), lst, item_dtos, raw_items)}
    end
  end

  defp sync_expense_if_completed(user_id, %ShoppingList{status: "completed", expense_id: eid} = lst, st, now)
       when not is_nil(eid) do
    items = list_items_of_list(lst.id)
    total = purchased_total(items)
    max_total = Decimal.new("1000000000000")

    if Decimal.compare(total, 0) == :gt and Decimal.compare(total, max_total) != :gt do
      from(e in Expense, where: e.user_id == ^user_id and e.id == ^eid)
      |> Repo.update_all(
        set: [
          date: lst.shopping_date,
          amount: total,
          currency: lst.currency,
          category: lst.category,
          description: expense_description_for_list(st.name, lst.title),
          updated_at: now
        ]
      )
    end

    :ok
  end

  defp sync_expense_if_completed(_, _, _, _), do: :ok

  defp build_initial_items(lid, init_reqs, prod_map, now) do
    init_reqs
    |> Enum.with_index()
    |> Enum.reduce_while({:ok, []}, fn {raw_ir, pos}, {:ok, acc} ->
      with {:ok, ir} <- parse_create_item(raw_ir),
           prod when not is_nil(prod) <- Map.get(prod_map, ir.product_id) || product_not_found(),
           :ok <- validate_item(ir.quantity, ir.unit_price, ir.total_price, ir.notes) do
        chosen_unit = ir.unit || prod.default_unit || "unit"
        {up, tp} = Pricing.resolve_item_prices(ir.quantity, ir.unit_price, ir.total_price)

        row = %ShoppingListItem{
          id: Ecto.UUID.generate(),
          shopping_list_id: lid,
          product_id: prod.id,
          unit: chosen_unit,
          quantity: ir.quantity,
          unit_price: up,
          total_price: tp,
          purchased: ir.purchased,
          notes: Validation.normalize_optional(ir.notes),
          position: pos,
          created_at: now,
          updated_at: now
        }

        {:cont, {:ok, [row | acc]}}
      else
        err -> {:halt, err}
      end
    end)
    |> case do
      {:ok, rows} -> {:ok, Enum.reverse(rows)}
      err -> err
    end
  end

  # ------------------------------------------------------------------ Parsing & Validation

  defp parse_store(%{"name" => name} = params) when is_binary(name) do
    address = Map.get(params, "address")
    lat = Map.get(params, "latitude")
    lon = Map.get(params, "longitude")

    cond do
      not (is_nil(address) or is_binary(address)) ->
        {:error, :bad_request, "key \"address\" must be a string or null"}

      not (is_nil(lat) or is_number(lat)) ->
        {:error, :bad_request, "key \"latitude\" must be a number or null"}

      not (is_nil(lon) or is_number(lon)) ->
        {:error, :bad_request, "key \"longitude\" must be a number or null"}

      true ->
        {:ok,
         %{
           name: name,
           address: address,
           latitude: if(is_number(lat), do: lat * 1.0, else: nil),
           longitude: if(is_number(lon), do: lon * 1.0, else: nil)
         }}
    end
  end

  defp parse_store(_), do: {:error, :bad_request, "key \"name\" must be a string"}

  defp merge_patch_store(existing, params) do
    name =
      case Map.fetch(params, "name") do
        :error -> {:ok, existing.name}
        {:ok, nil} -> {:ok, existing.name}
        {:ok, s} when is_binary(s) -> {:ok, s}
        _ -> {:error, :bad_request, "key \"name\" must be a string"}
      end

    address =
      case Map.fetch(params, "address") do
        :error -> {:ok, existing.address}
        {:ok, nil} -> {:ok, nil}
        {:ok, s} when is_binary(s) -> {:ok, s}
        _ -> {:error, :bad_request, "key \"address\" must be a string or null"}
      end

    lat =
      case Map.fetch(params, "latitude") do
        :error -> {:ok, existing.latitude}
        {:ok, nil} -> {:ok, nil}
        {:ok, n} when is_number(n) -> {:ok, n * 1.0}
        _ -> {:error, :bad_request, "key \"latitude\" must be a number or null"}
      end

    lon =
      case Map.fetch(params, "longitude") do
        :error -> {:ok, existing.longitude}
        {:ok, nil} -> {:ok, nil}
        {:ok, n} when is_number(n) -> {:ok, n * 1.0}
        _ -> {:error, :bad_request, "key \"longitude\" must be a number or null"}
      end

    with {:ok, n} <- name, {:ok, a} <- address, {:ok, la} <- lat, {:ok, lo} <- lon do
      {:ok, %{name: n, address: a, latitude: la, longitude: lo}}
    end
  end

  defp validate_store(req) do
    Validation.run_checks([
      Validation.require_text("name", 80, req.name),
      Validation.optional_text("address", 300, req.address),
      Validation.check(is_nil(req.latitude) == is_nil(req.longitude), "latitude", "Provide both latitude and longitude, or neither"),
      Validation.check(is_nil(req.latitude) or (req.latitude >= -90 and req.latitude <= 90), "latitude", "Must be between -90 and 90"),
      Validation.check(is_nil(req.longitude) or (req.longitude >= -180 and req.longitude <= 180), "longitude", "Must be between -180 and 180")
    ])
  end

  defp parse_product(%{"name" => name, "defaultUnit" => unit} = params)
       when is_binary(name) and is_binary(unit) do
    brand = Map.get(params, "brand")
    pres = Map.get(params, "presentation")

    cond do
      unit not in @units ->
        {:error, :bad_request, "defaultUnit must be one of: #{Enum.join(@units, ", ")}"}

      not (is_nil(brand) or is_binary(brand)) ->
        {:error, :bad_request, "key \"brand\" must be a string or null"}

      not (is_nil(pres) or is_binary(pres)) ->
        {:error, :bad_request, "key \"presentation\" must be a string or null"}

      true ->
        {:ok, %{name: name, brand: brand, presentation: pres, default_unit: unit}}
    end
  end

  defp parse_product(_), do: {:error, :bad_request, "keys \"name\" and \"defaultUnit\" are required"}

  defp merge_patch_product(existing, params) do
    name =
      case Map.fetch(params, "name") do
        :error -> {:ok, existing.name}
        {:ok, nil} -> {:ok, existing.name}
        {:ok, s} when is_binary(s) -> {:ok, s}
        _ -> {:error, :bad_request, "key \"name\" must be a string"}
      end

    brand =
      case Map.fetch(params, "brand") do
        :error -> {:ok, existing.brand}
        {:ok, nil} -> {:ok, nil}
        {:ok, s} when is_binary(s) -> {:ok, s}
        _ -> {:error, :bad_request, "key \"brand\" must be a string or null"}
      end

    pres =
      case Map.fetch(params, "presentation") do
        :error -> {:ok, existing.presentation}
        {:ok, nil} -> {:ok, nil}
        {:ok, s} when is_binary(s) -> {:ok, s}
        _ -> {:error, :bad_request, "key \"presentation\" must be a string or null"}
      end

    unit =
      case Map.fetch(params, "defaultUnit") do
        :error -> {:ok, existing.default_unit}
        {:ok, nil} -> {:ok, existing.default_unit}
        {:ok, u} when u in @units -> {:ok, u}
        _ -> {:error, :bad_request, "defaultUnit must be one of: #{Enum.join(@units, ", ")}"}
      end

    with {:ok, n} <- name, {:ok, b} <- brand, {:ok, p} <- pres, {:ok, u} <- unit do
      {:ok, %{name: n, brand: b, presentation: p, default_unit: u}}
    end
  end

  defp validate_product(req) do
    Validation.run_checks([
      Validation.require_text("name", 120, req.name),
      Validation.optional_text("brand", 80, req.brand),
      Validation.optional_text("presentation", 80, req.presentation)
    ])
  end

  defp parse_create_list(%{"storeId" => raw_sid, "shoppingDate" => raw_date, "currency" => currency} = params)
       when is_binary(raw_sid) and is_binary(currency) do
    title = Map.get(params, "title")
    category = Map.get(params, "category") || "groceries"
    notes = Map.get(params, "notes")
    items = Map.get(params, "items") || []

    cond do
      not (is_nil(title) or is_binary(title)) ->
        {:error, :bad_request, "key \"title\" must be a string or null"}

      not is_binary(category) ->
        {:error, :bad_request, "key \"category\" must be a string"}

      not (is_nil(notes) or is_binary(notes)) ->
        {:error, :bad_request, "key \"notes\" must be a string or null"}

      not is_list(items) ->
        {:error, :bad_request, "key \"items\" must be a list"}

      true ->
        with {:ok, sid} <- cast_uuid_body(raw_sid, "storeId"),
             {:ok, date} <- cast_date_body(raw_date, "shoppingDate") do
          {:ok,
           %{
             store_id: sid,
             title: title,
             shopping_date: date,
             currency: currency,
             category: category,
             notes: notes,
             items: items
           }}
        end
    end
  end

  defp parse_create_list(_), do: {:error, :bad_request, "invalid shopping list create payload"}

  defp parse_update_list(%{
         "storeId" => raw_sid,
         "shoppingDate" => raw_date,
         "currency" => currency,
         "category" => category
       } = params)
       when is_binary(raw_sid) and is_binary(currency) and is_binary(category) do
    title = Map.get(params, "title")
    notes = Map.get(params, "notes")

    cond do
      not (is_nil(title) or is_binary(title)) ->
        {:error, :bad_request, "key \"title\" must be a string or null"}

      not (is_nil(notes) or is_binary(notes)) ->
        {:error, :bad_request, "key \"notes\" must be a string or null"}

      true ->
        with {:ok, sid} <- cast_uuid_body(raw_sid, "storeId"),
             {:ok, date} <- cast_date_body(raw_date, "shoppingDate") do
          {:ok, %{store_id: sid, title: title, shopping_date: date, currency: currency, category: category, notes: notes}}
        end
    end
  end

  defp parse_update_list(_), do: {:error, :bad_request, "invalid shopping list update payload"}

  defp merge_patch_list(existing, params) do
    store_id =
      case Map.fetch(params, "storeId") do
        :error -> {:ok, existing.store_id}
        {:ok, nil} -> {:ok, existing.store_id}
        {:ok, s} -> cast_uuid_body(s, "storeId")
      end

    title =
      case Map.fetch(params, "title") do
        :error -> {:ok, existing.title}
        {:ok, nil} -> {:ok, nil}
        {:ok, s} when is_binary(s) -> {:ok, s}
        _ -> {:error, :bad_request, "key \"title\" must be a string or null"}
      end

    date =
      case Map.fetch(params, "shoppingDate") do
        :error -> {:ok, existing.shopping_date}
        {:ok, nil} -> {:ok, existing.shopping_date}
        {:ok, d} -> cast_date_body(d, "shoppingDate")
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

    notes =
      case Map.fetch(params, "notes") do
        :error -> {:ok, existing.notes}
        {:ok, nil} -> {:ok, nil}
        {:ok, s} when is_binary(s) -> {:ok, s}
        _ -> {:error, :bad_request, "key \"notes\" must be a string or null"}
      end

    with {:ok, sid} <- store_id,
         {:ok, t} <- title,
         {:ok, d} <- date,
         {:ok, c} <- currency,
         {:ok, cat} <- category,
         {:ok, n} <- notes do
      {:ok, %{store_id: sid, title: t, shopping_date: d, currency: c, category: cat, notes: n}}
    end
  end

  defp validate_list(title, currency, category, notes) do
    Validation.run_checks(list_checks(title, currency, category, notes))
  end

  defp validate_list_with_status(status, today, req) do
    extra = if status == "completed", do: [Validation.not_future(today, "shoppingDate", req.shopping_date)], else: []
    Validation.run_checks(list_checks(req.title, req.currency, req.category, req.notes) ++ extra)
  end

  defp list_checks(title, currency, category, notes) do
    [
      Validation.optional_text("title", 120, title),
      Validation.currency_code("currency", currency),
      Validation.one_of("category", Expenses.categories(), category),
      Validation.optional_text("notes", 500, notes)
    ]
  end

  defp parse_create_item(%{"productId" => raw_pid, "quantity" => raw_qty} = params) when is_number(raw_qty) do
    unit = Map.get(params, "unit")
    purchased = Map.get(params, "purchased")
    notes = Map.get(params, "notes")

    cond do
      not (is_nil(unit) or unit in @units) ->
        {:error, :bad_request, "unit must be one of: #{Enum.join(@units, ", ")}"}

      not (is_nil(purchased) or is_boolean(purchased)) ->
        {:error, :bad_request, "key \"purchased\" must be a boolean"}

      not (is_nil(notes) or is_binary(notes)) ->
        {:error, :bad_request, "key \"notes\" must be a string or null"}

      true ->
        with {:ok, pid} <- cast_uuid_body(raw_pid, "productId"),
             {:ok, qty} <- JsonNumber.parse(raw_qty),
             {:ok, up} <- parse_opt_number(Map.get(params, "unitPrice"), "unitPrice"),
             {:ok, tp} <- parse_opt_number(Map.get(params, "totalPrice"), "totalPrice") do
          {:ok,
           %{
             product_id: pid,
             unit: unit,
             quantity: qty,
             unit_price: up,
             total_price: tp,
             purchased: purchased == true,
             notes: notes
           }}
        end
    end
  end

  defp parse_create_item(_), do: {:error, :bad_request, "invalid shopping item payload"}

  defp parse_update_item(%{"unit" => unit, "quantity" => raw_qty, "purchased" => purchased} = params)
       when unit in @units and is_number(raw_qty) and is_boolean(purchased) do
    notes = Map.get(params, "notes")

    if not (is_nil(notes) or is_binary(notes)) do
      {:error, :bad_request, "key \"notes\" must be a string or null"}
    else
      with {:ok, qty} <- JsonNumber.parse(raw_qty),
           {:ok, up} <- parse_opt_number(Map.get(params, "unitPrice"), "unitPrice"),
           {:ok, tp} <- parse_opt_number(Map.get(params, "totalPrice"), "totalPrice") do
        {:ok, %{unit: unit, quantity: qty, unit_price: up, total_price: tp, purchased: purchased, notes: notes}}
      end
    end
  end

  defp parse_update_item(_), do: {:error, :bad_request, "invalid shopping item update payload"}

  defp merge_patch_item(existing, params) do
    unit =
      case Map.fetch(params, "unit") do
        :error -> {:ok, existing.unit}
        {:ok, nil} -> {:ok, existing.unit}
        {:ok, u} when u in @units -> {:ok, u}
        _ -> {:error, :bad_request, "unit must be one of: #{Enum.join(@units, ", ")}"}
      end

    qty_present? = Map.has_key?(params, "quantity") and not is_nil(params["quantity"])

    qty =
      case Map.fetch(params, "quantity") do
        :error -> {:ok, existing.quantity}
        {:ok, nil} -> {:ok, existing.quantity}
        {:ok, n} when is_number(n) -> JsonNumber.parse(n)
        _ -> {:error, :bad_request, "key \"quantity\" must be a number"}
      end

    up_pair =
      case Map.fetch(params, "unitPrice") do
        :error -> {:ok, :absent}
        {:ok, nil} -> {:ok, {:present, nil}}
        {:ok, n} when is_number(n) ->
          {:ok, d} = JsonNumber.parse(n)
          {:ok, {:present, d}}
        _ -> {:error, :bad_request, "key \"unitPrice\" must be a number or null"}
      end

    tp_pair =
      case Map.fetch(params, "totalPrice") do
        :error -> {:ok, :absent}
        {:ok, nil} -> {:ok, {:present, nil}}
        {:ok, n} when is_number(n) ->
          {:ok, d} = JsonNumber.parse(n)
          {:ok, {:present, d}}
        _ -> {:error, :bad_request, "key \"totalPrice\" must be a number or null"}
      end

    purchased =
      case Map.fetch(params, "purchased") do
        :error -> {:ok, existing.purchased}
        {:ok, nil} -> {:ok, existing.purchased}
        {:ok, b} when is_boolean(b) -> {:ok, b}
        _ -> {:error, :bad_request, "key \"purchased\" must be a boolean"}
      end

    notes =
      case Map.fetch(params, "notes") do
        :error -> {:ok, existing.notes}
        {:ok, nil} -> {:ok, nil}
        {:ok, s} when is_binary(s) -> {:ok, s}
        _ -> {:error, :bad_request, "key \"notes\" must be a string or null"}
      end

    with {:ok, u} <- unit,
         {:ok, q} <- qty,
         {:ok, up_st} <- up_pair,
         {:ok, tp_st} <- tp_pair,
         {:ok, pur} <- purchased,
         {:ok, n} <- notes do
      {final_up, final_tp} =
        case {up_st, tp_st} do
          {{:present, up}, :absent} -> {up, nil}
          {:absent, {:present, tp}} -> {nil, tp}
          {{:present, up}, {:present, tp}} -> {up, tp}
          {:absent, :absent} ->
            if qty_present? and not is_nil(existing.unit_price) do
              {existing.unit_price, nil}
            else
              {existing.unit_price, existing.total_price}
            end
        end

      {:ok, %{unit: u, quantity: q, unit_price: final_up, total_price: final_tp, purchased: pur, notes: n}}
    end
  end

  defp validate_item(qty, m_unit, m_total, notes) do
    max_qty = Decimal.new("100000000")
    max_money = Decimal.new("1000000000000")

    opt_money = fn field, val ->
      if is_nil(val) do
        nil
      else
        Validation.check(
          Decimal.compare(val, 0) != :lt and Decimal.compare(val, max_money) != :gt,
          field,
          "Must be between 0 and 1,000,000,000,000"
        )
      end
    end

    opt_scale = fn field, val, places ->
      if is_nil(val) do
        nil
      else
        Validation.check(JsonNumber.max_scale?(val, places), field, "Use at most #{places} decimal places")
      end
    end

    Validation.run_checks([
      Validation.check(
        Decimal.compare(qty, 0) == :gt and Decimal.compare(qty, max_qty) != :gt,
        "quantity",
        "Must be more than 0 and at most 100,000,000"
      ),
      Validation.check(JsonNumber.max_scale?(qty, 3), "quantity", "Use at most 3 decimal places"),
      opt_money.("unitPrice", m_unit),
      opt_scale.("unitPrice", m_unit, 4),
      opt_money.("totalPrice", m_total),
      opt_scale.("totalPrice", m_total, 2),
      Validation.optional_text("notes", 200, notes)
    ])
  end

  defp parse_opt_number(nil, _field), do: {:ok, nil}
  defp parse_opt_number(n, _field) when is_number(n), do: JsonNumber.parse(n)
  defp parse_opt_number(_, field), do: {:error, :bad_request, "key #{inspect(field)} must be a number or null"}

  defp cast_uuid_body(raw, field) when is_binary(raw) do
    case Ecto.UUID.cast(String.trim(raw)) do
      {:ok, id} -> {:ok, id}
      :error -> {:error, :bad_request, "key #{inspect(field)} must be a valid UUID"}
    end
  end

  defp cast_uuid_body(_, field), do: {:error, :bad_request, "key #{inspect(field)} must be a valid UUID"}

  defp cast_date_body(raw, field) do
    case Validation.parse_iso_date(raw) do
      {:ok, d} -> {:ok, d}
      :error -> {:error, :bad_request, "key #{inspect(field)} must be a YYYY-MM-DD date"}
    end
  end

  defp require_store(user_id, store_id) do
    case Repo.one(from s in Store, where: s.user_id == ^user_id and s.id == ^store_id) do
      nil -> store_not_found()
      s -> {:ok, s}
    end
  end

  defp require_product(user_id, product_id) do
    case Repo.one(from p in Product, where: p.user_id == ^user_id and p.id == ^product_id) do
      nil -> product_not_found()
      p -> {:ok, p}
    end
  end

  defp require_list(user_id, list_id) do
    case Repo.one(from l in ShoppingList, where: l.user_id == ^user_id and l.id == ^list_id) do
      nil -> list_not_found()
      l -> {:ok, l}
    end
  end

  defp require_item(list_id, item_id) do
    case Repo.one(from i in ShoppingListItem, where: i.shopping_list_id == ^list_id and i.id == ^item_id) do
      nil -> item_not_found()
      i -> {:ok, i}
    end
  end

  defp store_not_found, do: {:error, 404, "STORE_NOT_FOUND", "No store with this id."}
  defp product_not_found, do: {:error, 404, "PRODUCT_NOT_FOUND", "No product with this id."}
  defp list_not_found, do: {:error, 404, "SHOPPING_LIST_NOT_FOUND", "No shopping list with this id."}
  defp item_not_found, do: {:error, 404, "SHOPPING_ITEM_NOT_FOUND", "No item with this id in this shopping list."}
end
