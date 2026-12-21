defmodule PersonalFinancial.RateLimiterTest do
  use ExUnit.Case, async: false

  alias PersonalFinancial.RateLimiter

  setup do
    RateLimiter.clear_all()
    :ok
  end

  test "sliding window enforces max_requests and recovers after window elapses" do
    rule = %{max_requests: 2, window_seconds: 60}
    t0 = 1_700_000_000_000

    assert {:allowed, 1} = RateLimiter.check_and_record("ip:1", [rule], 1, t0)
    assert {:allowed, 0} = RateLimiter.check_and_record("ip:1", [rule], 1, t0 + 10_000)
    assert {:exceeded, retry} = RateLimiter.check_and_record("ip:1", [rule], 1, t0 + 20_000)
    assert retry == 40

    # Once t0 expires past 60s window, request is allowed again
    assert {:allowed, 0} = RateLimiter.check_and_record("ip:1", [rule], 1, t0 + 61_000)
  end

  test "check_exceeded + record_hit + reset_key tracks failed attempts" do
    rule = %{max_requests: 2, window_seconds: 60}
    t0 = 1_700_000_000_000

    assert {:allowed, 2} = RateLimiter.check_exceeded("acct:ada", rule, t0)
    :ok = RateLimiter.record_hit("acct:ada", 60, t0)
    :ok = RateLimiter.record_hit("acct:ada", 60, t0 + 1_000)
    assert {:exceeded, _} = RateLimiter.check_exceeded("acct:ada", rule, t0 + 2_000)

    :ok = RateLimiter.reset_key("acct:ada")
    assert {:allowed, 2} = RateLimiter.check_exceeded("acct:ada", rule, t0 + 3_000)
  end
end
