defmodule Tune.RunLimits do
  @moduledoc false

  @doc "Converts a timeout in milliseconds to a monotonic deadline."
  @spec expiration(timeout() | nil) :: integer() | nil
  def expiration(timeout) when is_integer(timeout),
    do: System.monotonic_time(:millisecond) + timeout

  def expiration(_timeout), do: nil

  @doc "Returns milliseconds until the deadline or infinity for an unlimited run."
  @spec remaining(integer() | nil) :: timeout()
  def remaining(nil), do: :infinity
  def remaining(expires_at), do: max(expires_at - System.monotonic_time(:millisecond), 0)

  @doc "Reports whether cancellation or the deadline requires a stop."
  @spec check(map()) :: :ok | {:stopped, atom()}
  def check(limits) do
    case stop_reason(limits[:expires_at], limits[:cancel]) do
      nil -> :ok
      reason -> {:stopped, reason}
    end
  end

  @doc "Checks cancellation before checking the deadline."
  @spec stop_reason(integer() | nil, function() | nil) :: :cancelled | :deadline | nil
  def stop_reason(expires_at, cancel) do
    cond do
      cancel && cancel.() -> :cancelled
      remaining(expires_at) == 0 -> :deadline
      true -> nil
    end
  end

  @doc "Caps the wait at 20 milliseconds when a cancellation callback is present."
  @spec wait_interval(timeout(), (-> boolean()) | nil) :: timeout()
  def wait_interval(timeout, nil), do: timeout
  def wait_interval(timeout, _cancel), do: min(20, timeout)
end
