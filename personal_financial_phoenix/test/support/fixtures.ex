defmodule PersonalFinancial.Fixtures do
  alias PersonalFinancial.Accounts
  alias PersonalFinancial.Accounts.{Session, User}
  alias PersonalFinancial.Repo

  def create_user_fixture(attrs \\ %{}) do
    now = DateTime.utc_now()
    uid = Map.get(attrs, :id, Ecto.UUID.generate())
    username = Map.get(attrs, :username, "user-#{System.unique_integer([:positive])}@example.com")
    password = Map.get(attrs, :password, "SuperSecret123!")
    status = Map.get(attrs, :status, "enabled")
    email_verified_at = Map.get(attrs, :email_verified_at, now)

    user =
      %User{
        id: uid,
        username: username,
        password_hash: Bcrypt.hash_pwd_salt(password),
        status: status,
        email_verified_at: email_verified_at,
        created_at: now
      }
      |> Repo.insert!()

    {user, password}
  end

  def create_session_fixture(%User{id: uid}, opts \\ []) do
    now = DateTime.utc_now()
    ttl = Keyword.get(opts, :ttl_seconds, 3600)
    {token, token_hash} = Accounts.new_session_token()

    session =
      %Session{
        token_hash: token_hash,
        user_id: uid,
        created_at: now,
        expires_at: DateTime.add(now, ttl, :second)
      }
      |> Repo.insert!()

    {token, session}
  end

  def valid_assessment_payload(overrides \\ %{}) do
    base = %{
      "capacity" => %{
        "timeHorizonYears" => 15,
        "emergencyFundMonths" => 6,
        "investableAmount" => 25_000.5,
        "monthlyContribution" => 500,
        "currency" => "USD"
      },
      "tolerance" => %{
        "experienceLevel" => "intermediate",
        "maxAcceptableLossPct" => 20,
        "marketDropReaction" => "hold",
        "esgPreference" => false
      }
    }

    Map.merge(base, overrides)
  end

  def valid_profile_payload(overrides \\ %{}) do
    base = %{
      "firstname" => "Ada",
      "lastname" => "Lovelace",
      "email" => "ada@example.com",
      "cellphone" => "+1 555-0100",
      "phone" => "",
      "gender" => "Female",
      "address" => "10 Downing St",
      "city" => "London"
    }

    Map.merge(base, overrides)
  end
end
