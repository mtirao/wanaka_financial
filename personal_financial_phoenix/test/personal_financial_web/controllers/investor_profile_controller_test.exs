defmodule PersonalFinancialWeb.InvestorProfileControllerTest do
  use PersonalFinancialWeb.ConnCase, async: false

  test "GET returns 404 before assessment, PUT scores and serializes numeric JSON fields", %{conn: conn} do
    {user, _} = create_user_fixture()
    {token, _} = create_session_fixture(user)

    assert conn |> with_session_cookie(token) |> get("/api/investor-profile") |> json_response(404)
           |> Map.get("errorCode") == "INVESTOR_PROFILE_NOT_FOUND"

    # Nested 422 validation errors match Haskell keys
    bad_payload =
      put_in(valid_assessment_payload(), ["capacity", "timeHorizonYears"], 0)
      |> put_in(["capacity", "investableAmount"], 10.123)

    resp_invalid =
      build_conn()
      |> with_session_cookie(token)
      |> put_json_headers()
      |> put("/api/investor-profile", bad_payload)

    fields = json_response(resp_invalid, 422)["errorDetails"]["fields"]
    assert fields["capacity.timeHorizonYears"] != nil
    assert fields["capacity.investableAmount"] != nil

    # Valid PUT -> 200 with numeric JSON fields (not strings!)
    resp_put =
      build_conn()
      |> with_session_cookie(token)
      |> put_json_headers()
      |> put("/api/investor-profile", valid_assessment_payload())

    body = json_response(resp_put, 200)
    assert body["capacityScore"] == 96
    assert body["toleranceScore"] == 60
    assert body["riskScore"] == 60
    assert body["riskTier"] == "growth"
    assert body["targetAllocation"]["equitiesPct"] == 80
    assert body["reviewRequired"] == false
    assert is_number(body["capacity"]["investableAmount"])
    assert body["capacity"]["investableAmount"] == 25_000.5
    assert is_number(body["capacity"]["monthlyContribution"])
    assert body["capacity"]["monthlyContribution"] == 500

    first_created_at = body["createdAt"]

    # Second PUT preserves createdAt
    Process.sleep(10)

    updated_payload = put_in(valid_assessment_payload(), ["tolerance", "marketDropReaction"], "sell_everything")

    resp_put2 =
      build_conn()
      |> with_session_cookie(token)
      |> put_json_headers()
      |> put("/api/investor-profile", updated_payload)

    body2 = json_response(resp_put2, 200)
    assert body2["createdAt"] == first_created_at
    assert body2["riskTier"] == "moderate"
    assert body2["riskScore"] == 25
  end
end
