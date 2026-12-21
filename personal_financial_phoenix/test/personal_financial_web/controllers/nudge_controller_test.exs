defmodule PersonalFinancialWeb.NudgeControllerTest do
  use PersonalFinancialWeb.ConnCase, async: false

  alias PersonalFinancial.Expenses.Expense
  alias PersonalFinancial.Nudges.Analysis
  alias PersonalFinancial.Repo

  test "trigger_before handles midnight rollover cleanly" do
    assert Analysis.trigger_before(1, 0) == %{day: "Sunday", hour: 23, minute: 30}
    assert Analysis.trigger_before(5, 20) == %{day: "Friday", hour: 19, minute: 30}
  end

  test "nudges dashboard, goal upsert, analyze, history, and resolve (ungated by investor profile)", %{conn: conn} do
    # Deliberately NO investor profile -> nudges MUST remain ungated
    {user, _} = create_user_fixture()
    {token, _} = create_session_fixture(user)

    dash0 = conn |> with_session_cookie(token) |> get("/api/nudges") |> json_response(200)
    assert dash0["goal"] == nil
    assert dash0["stats"]["totalNudges"] == 0

    # Upsert North Star savings goal
    goal =
      build_conn()
      |> with_session_cookie(token)
      |> put_json_headers()
      |> put("/api/nudges/goal", %{
        "goalName" => "Tokyo Trip",
        "targetAmount" => 2000,
        "currentAmount" => 200,
        "currency" => "USD",
        "targetCategories" => ["dining", "shopping"]
      })
      |> json_response(200)

    assert goal["goalName"] == "Tokyo Trip"
    assert goal["progressPct"] == 10

    # Analyze with < 5 expenses -> 422 INSUFFICIENT_EXPENSE_DATA
    resp_insuff = build_conn() |> with_session_cookie(token) |> post("/api/nudges/analyze", %{})
    assert json_response(resp_insuff, 422)["errorCode"] == "INSUFFICIENT_EXPENSE_DATA"

    # Insert 5 recent expenses (3 Friday 20:00 dining + 2 groceries)
    now = DateTime.utc_now()
    today = Date.utc_today()

    for i <- 1..3 do
      %Expense{
        id: Ecto.UUID.generate(),
        user_id: user.id,
        date: Date.add(today, -i),
        spent_time: "20:15",
        amount: Decimal.new("40.00"),
        currency: "USD",
        category: "dining",
        description: "Dinner #{i}",
        created_at: now,
        updated_at: now
      }
      |> Repo.insert!()
    end

    for i <- 4..5 do
      %Expense{
        id: Ecto.UUID.generate(),
        user_id: user.id,
        date: Date.add(today, -i),
        spent_time: "12:00",
        amount: Decimal.new("25.00"),
        currency: "USD",
        category: "groceries",
        description: "Market #{i}",
        created_at: now,
        updated_at: now
      }
      |> Repo.insert!()
    end

    # Analyze succeeds and logs a pending nudge
    pred = build_conn() |> with_session_cookie(token) |> post("/api/nudges/analyze?tzOffsetMinutes=0&lookbackDays=30", %{}) |> json_response(200)
    assert pred["criticalCategory"] == "dining"
    assert pred["averageCriticalHour"] == 20
    assert pred["triggerTime"]["hour"] == 19
    assert pred["triggerTime"]["minute"] == 30
    assert pred["suggestedMessage"] =~ "Tokyo Trip"
    nudge_id = pred["loggedNudgeId"]

    # History returns the logged nudge
    hist = build_conn() |> with_session_cookie(token) |> get("/api/nudges/history?limit=10") |> json_response(200)
    assert length(hist) == 1
    assert hd(hist)["id"] == nudge_id

    # Resolve as avoided -> credits goal rescuedCashTotal & currentAmount
    resolved =
      build_conn()
      |> with_session_cookie(token)
      |> put_json_headers()
      |> post("/api/nudges/#{nudge_id}/resolve", %{"outcome" => "avoided", "actualSaved" => 50})
      |> json_response(200)

    assert resolved["outcome"] == "avoided"
    assert resolved["actualSaved"] == 50

    # Re-resolving -> 409 NUDGE_ALREADY_RESOLVED
    resp_again =
      build_conn()
      |> with_session_cookie(token)
      |> put_json_headers()
      |> post("/api/nudges/#{nudge_id}/resolve", %{"outcome" => "dismissed"})

    assert json_response(resp_again, 409)["errorCode"] == "NUDGE_ALREADY_RESOLVED"

    # Dashboard reflects updated goal & stats
    dash1 = build_conn() |> with_session_cookie(token) |> get("/api/nudges") |> json_response(200)
    assert dash1["goal"]["rescuedCashTotal"] == 50
    assert dash1["goal"]["currentAmount"] == 250
    assert dash1["stats"]["avoidanceRatePct"] == 100

    # Account export includes nudges
    export = build_conn() |> with_session_cookie(token) |> get("/api/account/export") |> json_response(200)
    assert export["nudges"]["goal"]["goalName"] == "Tokyo Trip"
    assert length(export["nudges"]["logs"]) == 1
  end
end
