defmodule EquityDashboard.AccountsTest do
  use EquityDashboard.DataCase, async: true

  alias EquityDashboard.Accounts

  test "authenticates existing Wanaka users via bcrypt and shared sessions table" do
    {user, pw} = create_user_fixture()

    assert {:ok, %{token: token}} = Accounts.login(user.username, pw, true)
    assert {:ok, %{user_id: uid, username: uname}} = Accounts.authenticate_session_token(token)
    assert uid == user.id
    assert uname == user.username

    assert {:error, :invalid_credentials, _} = Accounts.login(user.username, "wrong-password")

    assert :ok = Accounts.logout(token)
    assert :error = Accounts.authenticate_session_token(token)
  end

  test "rejects disabled users" do
    {user, pw} = create_user_fixture(status: "disabled")
    assert {:error, :account_disabled, _} = Accounts.login(user.username, pw)
  end
end
