defmodule PersonalFinancialWeb.Plugs.InvestorProfileGateTest do
  use PersonalFinancialWeb.ConnCase, async: false

  alias PersonalFinancial.InvestorProfiles
  alias PersonalFinancial.InvestorProfiles.InvestorProfile
  alias PersonalFinancial.Repo
  alias PersonalFinancialWeb.Plugs.InvestorProfileGate

  test "blocks with 403 INVESTOR_PROFILE_REQUIRED when user has no profile", %{conn: conn} do
    {user, _} = create_user_fixture()

    conn =
      conn
      |> assign(:current_user, %{user_id: user.id})
      |> InvestorProfileGate.call([])

    assert conn.halted
    assert conn.status == 403
    assert Jason.decode!(conn.resp_body)["errorCode"] == "INVESTOR_PROFILE_REQUIRED"
  end

  test "blocks with 403 INVESTOR_PROFILE_EXPIRED and reviewDueAt when older than 1 year", %{conn: conn} do
    {user, _} = create_user_fixture()
    old_time = DateTime.add(DateTime.utc_now(), -400 * 86_400, :second)
    {:ok, _} = InvestorProfiles.assess(user.id, valid_assessment_payload(), old_time)

    conn =
      conn
      |> assign(:current_user, %{user_id: user.id})
      |> InvestorProfileGate.call([])

    assert conn.halted
    assert conn.status == 403
    body = Jason.decode!(conn.resp_body)
    assert body["errorCode"] == "INVESTOR_PROFILE_EXPIRED"
    assert is_binary(body["errorDetails"]["reviewDueAt"])
  end

  test "allows request through when investor profile is current", %{conn: conn} do
    {user, _} = create_user_fixture()
    {:ok, _} = InvestorProfiles.assess(user.id, valid_assessment_payload())
    assert Repo.get(InvestorProfile, user.id) != nil

    conn =
      conn
      |> assign(:current_user, %{user_id: user.id})
      |> InvestorProfileGate.call([])

    refute conn.halted
  end
end
