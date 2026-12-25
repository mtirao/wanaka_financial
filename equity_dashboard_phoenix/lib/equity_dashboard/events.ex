defmodule EquityDashboard.Events do
  @moduledoc """
  Per-user Phoenix PubSub event bus for live UI synchronization across tabs.
  """
  @pubsub EquityDashboard.PubSub

  def topic(user_id) when is_binary(user_id), do: "eq_user:#{user_id}"

  def subscribe(user_id) when is_binary(user_id) do
    Phoenix.PubSub.subscribe(@pubsub, topic(user_id))
  end

  def broadcast(user_id, event) when is_binary(user_id) and is_atom(event) do
    if Process.whereis(@pubsub) do
      Phoenix.PubSub.broadcast(@pubsub, topic(user_id), {:eq_user_event, event})
    else
      :ok
    end
  end
end
