defmodule PersonalFinancialWeb.Plugs.SecurityAndCsrfTest do
  use PersonalFinancialWeb.ConnCase, async: false

  test "GET /api/health returns 200 ok with standard security headers", %{conn: conn} do
    conn = get(conn, "/api/health")
    assert json_response(conn, 200) == %{"status" => "ok"}

    assert get_resp_header(conn, "x-content-type-options") == ["nosniff"]
    assert get_resp_header(conn, "x-frame-options") == ["DENY"]
    assert get_resp_header(conn, "referrer-policy") == ["strict-origin-when-cross-origin"]
    assert [csp] = get_resp_header(conn, "content-security-policy")
    assert csp =~ "frame-ancestors 'none'"
  end

  test "GET /api/openapi.json returns valid OpenAPI 3 document", %{conn: conn} do
    conn = get(conn, "/api/openapi.json")
    body = json_response(conn, 200)

    assert body["openapi"] =~ "3.0"
    assert is_map(body["paths"]["/api/health"])
    assert is_map(body["paths"]["/api/auth/login"])
    assert is_map(body["components"]["securitySchemes"]["sessionCookie"])
  end

  test "unknown route returns standard JSON error envelope 404 ROUTE_NOT_FOUND", %{conn: conn} do
    conn = conn |> put_json_headers() |> get("/api/does-not-exist")

    assert %{
             "errorCode" => "ROUTE_NOT_FOUND",
             "errorMessage" => _,
             "errorDetails" => nil
           } = json_response(conn, 404)
  end

  test "cross-site Origin header on POST is rejected with 403 CSRF_ORIGIN_MISMATCH", %{conn: conn} do
    conn =
      conn
      |> put_json_headers()
      |> put_req_header("origin", "https://evil.example.com")
      |> post("/api/auth/logout", %{})

    assert %{
             "errorCode" => "CSRF_ORIGIN_MISMATCH",
             "errorMessage" => "Cross-site request rejected.",
             "errorDetails" => nil
           } = json_response(conn, 403)
  end

  test "same-origin Origin header (via X-Forwarded-Host / X-Forwarded-Proto) passes CSRF check", %{conn: conn} do
    conn =
      conn
      |> put_json_headers()
      |> put_req_header("x-forwarded-host", "wanaka-personal-financial-phx.fly.dev")
      |> put_req_header("x-forwarded-proto", "https")
      |> put_req_header("origin", "https://wanaka-personal-financial-phx.fly.dev")
      |> post("/api/auth/logout", %{})

    assert json_response(conn, 200) == %{"ok" => true}
  end

  test "native clients without Origin/Referer headers pass CSRF check", %{conn: conn} do
    conn = conn |> put_json_headers() |> post("/api/auth/logout", %{})
    assert json_response(conn, 200) == %{"ok" => true}
  end
end
