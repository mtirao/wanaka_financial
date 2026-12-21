defmodule PersonalFinancialWeb.FxController do
  use PersonalFinancialWeb, :controller

  alias PersonalFinancial.Fx.{Cache, Math}

  def rates(conn, params) do
    base =
      case Map.get(params, "base") do
        b when is_binary(b) and b != "" -> b
        _ -> "USD"
      end

    json(conn, base |> Cache.get_fx_rates() |> Math.to_dto())
  end
end
