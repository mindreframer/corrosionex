defmodule Corrosionex.Telemetry do
  @moduledoc """
  Redacted, bounded-cardinality telemetry for application-owned handlers.

  Command spans emit `[:corrosionex, :command, :start | :stop | :exception]`.
  Lifecycle events use `[:corrosionex, :node, :start | :stop]`. Metadata contains
  only operation/result categories and actor identity where available—never SQL,
  parameters, rows, paths, bootstrap credentials, or TLS material.
  """

  @events [
    [:corrosionex, :command, :start],
    [:corrosionex, :command, :stop],
    [:corrosionex, :command, :exception],
    [:corrosionex, :node, :start],
    [:corrosionex, :node, :stop]
  ]

  def events, do: @events

  def span(operation, function) when is_atom(operation) and is_function(function, 0) do
    started = System.monotonic_time()

    :telemetry.execute([:corrosionex, :command, :start], %{system_time: System.system_time()}, %{
      operation: operation
    })

    try do
      result = function.()

      :telemetry.execute(
        [:corrosionex, :command, :stop],
        %{duration: System.monotonic_time() - started},
        %{operation: operation, result: result_category(result)}
      )

      result
    catch
      kind, reason ->
        :telemetry.execute(
          [:corrosionex, :command, :exception],
          %{duration: System.monotonic_time() - started},
          %{operation: operation, kind: kind, reason: exception_category(reason)}
        )

        :erlang.raise(kind, reason, __STACKTRACE__)
    end
  end

  def lifecycle(event, actor_id, state) when event in [:start, :stop] do
    :telemetry.execute(
      [:corrosionex, :node, event],
      %{system_time: System.system_time()},
      %{actor_id: actor_id, state: state}
    )
  end

  defp result_category({:ok, _}), do: :ok
  defp result_category(:ok), do: :ok
  defp result_category({:error, %{category: category}}), do: category
  defp result_category(_), do: :other

  defp exception_category(%{category: category}), do: category
  defp exception_category(_), do: :exception
end
