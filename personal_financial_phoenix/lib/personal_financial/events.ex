defmodule PersonalFinancial.Events do
  @moduledoc """
  Per-user Phoenix PubSub event bus so mutations coming from `/api/*` (iOS,
  Android, curl) or another browser tab live-update open LiveView dashboards
  without polling or page refreshes.
  """

  @pubsub PersonalFinancial.PubSub

  def topic(user_id) when is_binary(user_id), do: "user:#{user_id}"

  def shared_shopping_topic(token) when is_binary(token), do: "shared_shopping:#{token}"

  def subscribe(user_id) when is_binary(user_id) do
    Phoenix.PubSub.subscribe(@pubsub, topic(user_id))
  end

  def subscribe_shared_shopping(token) when is_binary(token) do
    Phoenix.PubSub.subscribe(@pubsub, shared_shopping_topic(token))
  end

  def broadcast(user_id, event) when is_binary(user_id) and is_atom(event) do
    if Process.whereis(@pubsub) do
      Phoenix.PubSub.broadcast(@pubsub, topic(user_id), {:user_event, event})
    else
      :ok
    end
  end

  def broadcast_shared_shopping(nil, _event), do: :ok

  def broadcast_shared_shopping(token, event) when is_binary(token) and is_atom(event) do
    if Process.whereis(@pubsub) do
      Phoenix.PubSub.broadcast(@pubsub, shared_shopping_topic(token), {:shared_shopping_event, event})
    else
      :ok
    end
  end
end
