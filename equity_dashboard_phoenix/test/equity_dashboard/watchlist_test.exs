defmodule EquityDashboard.WatchlistTest do
  use EquityDashboard.DataCase, async: true

  alias EquityDashboard.Watchlist

  test "upserts, lists, isolates per user, and deletes watchlist candidates" do
    {u1, _} = create_user_fixture()
    {u2, _} = create_user_fixture()

    assert {:ok, w1} =
             Watchlist.upsert_item(u1.id, %{
               "ticker" => "nvda",
               "company_name" => "NVIDIA",
               "currency" => "USD",
               "target_buy_price" => "115.50"
             })

    assert w1.ticker == "NVDA"
    assert [%{ticker: "NVDA"}] = Watchlist.list_items(u1.id)
    assert [] = Watchlist.list_items(u2.id)

    # Other user cannot delete u1's watchlist item
    assert {:error, :not_found} = Watchlist.delete_item(u2.id, w1.id)
    assert :ok = Watchlist.delete_item(u1.id, w1.id)
    assert [] = Watchlist.list_items(u1.id)
  end
end
