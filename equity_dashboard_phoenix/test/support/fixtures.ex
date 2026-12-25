defmodule EquityDashboard.Fixtures do
  alias EquityDashboard.{Accounts, InvestorProfiles, Repo}
  alias EquityDashboard.Accounts.{Session, User}

  def create_user_fixture(opts \\ []) do
    n = System.unique_integer([:positive])
    username = Keyword.get(opts, :username, "investor_#{n}@wanaka.test")
    password = Keyword.get(opts, :password, "SecretPass123!")
    status = Keyword.get(opts, :status, "enabled")
    now = DateTime.utc_now()

    user =
      %User{
        id: Ecto.UUID.generate(),
        username: username,
        password_hash: Bcrypt.hash_pwd_salt(password),
        status: status,
        email_verified_at: now,
        created_at: now
      }
      |> Repo.insert!()

    {user, password}
  end

  def create_session_fixture(%User{} = user) do
    {token, hash} = Accounts.new_session_token()
    now = DateTime.utc_now()

    session =
      %Session{
        token_hash: hash,
        user_id: user.id,
        created_at: now,
        expires_at: DateTime.add(now, 3600, :second)
      }
      |> Repo.insert!()

    {token, session}
  end

  def with_session_cookie(conn, token) do
    Plug.Test.put_req_cookie(conn, Accounts.cookie_name(), token)
  end

  def valid_assessment_params do
    %{
      "time_horizon_years" => "20",
      "emergency_fund_months" => "6",
      "investable_amount" => "25000",
      "monthly_contribution" => "1000",
      "currency" => "USD",
      "experience_level" => "intermediate",
      "max_acceptable_loss_pct" => "25",
      "market_drop_reaction" => "buy_more",
      "esg_preference" => "true"
    }
  end

  def assess_user!(user) do
    {:ok, profile} = InvestorProfiles.assess(user.id, valid_assessment_params())
    profile
  end
end
