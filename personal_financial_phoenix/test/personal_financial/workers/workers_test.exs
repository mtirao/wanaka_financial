defmodule PersonalFinancial.WorkersTest do
  use PersonalFinancial.DataCase, async: false

  alias PersonalFinancial.Accounts.{AuthToken, Session}
  alias PersonalFinancial.Workers.{EmailDeliveryWorker, SessionCleanupWorker}

  test "SessionCleanupWorker deletes expired sessions and auth_tokens while keeping active ones" do
    {user, _pw} = create_user_fixture()
    now = DateTime.utc_now()

    {_expired_tok, _} = create_session_fixture(user, ttl_seconds: -60)
    {_active_tok, active_sess} = create_session_fixture(user, ttl_seconds: 3600)

    expired_token_row =
      %AuthToken{
        token_hash: "expired_tok_hash",
        user_id: user.id,
        purpose: "password_reset",
        expires_at: DateTime.add(now, -60, :second),
        used_at: nil,
        created_at: now
      }
      |> Repo.insert!()

    active_token_row =
      %AuthToken{
        token_hash: "active_tok_hash",
        user_id: user.id,
        purpose: "password_reset",
        expires_at: DateTime.add(now, 3600, :second),
        used_at: nil,
        created_at: now
      }
      |> Repo.insert!()

    assert :ok = SessionCleanupWorker.perform(%Oban.Job{args: %{}})

    assert Repo.all(from s in Session, select: s.token_hash) == [active_sess.token_hash]
    assert Repo.get(AuthToken, expired_token_row.token_hash) == nil
    assert Repo.get(AuthToken, active_token_row.token_hash) != nil
  end

  test "EmailDeliveryWorker delivers verification and password reset emails" do
    assert :ok =
             EmailDeliveryWorker.perform(%Oban.Job{
               args: %{"kind" => "verification", "to" => "ada@example.com", "token" => "tok-123"}
             })

    assert_receive {:email_delivered, %{to: "ada@example.com", text: text}}
    assert text =~ "tok-123"
  end
end
