alias Corrosionex.{Config, Node}

protocol = fn term ->
  encoded = term |> :erlang.term_to_binary() |> Base.encode64()
  IO.puts("CORROSIONEX:#{encoded}")
end

config = %Config{
  path: System.fetch_env!("CORROSIONEX_DB"),
  bind: System.fetch_env!("CORROSIONEX_BIND"),
  advertise: System.fetch_env!("CORROSIONEX_ADVERTISE"),
  bootstrap:
    System.get_env("CORROSIONEX_BOOTSTRAP", "")
    |> String.split(",", trim: true),
  cluster_id: System.get_env("CORROSIONEX_CLUSTER_ID", "0") |> String.to_integer(),
  trusted_overlay: true,
  command_timeout: 10_000,
  startup_timeout: 20_000,
  shutdown_timeout: 10_000
}

case Node.start_link(config) do
  {:ok, node} ->
    protocol.({:ready, Node.status(node)})

    IO.stream(:stdio, :line)
    |> Enum.reduce_while(:ok, fn line, :ok ->
      command = line |> String.trim() |> Base.decode64!() |> :erlang.binary_to_term([:safe])

      case command do
        {ref, {:apply_schema, sql}} ->
          protocol.({ref, Node.apply_schema(node, sql)})
          {:cont, :ok}

        {ref, {:execute, sql, params}} ->
          protocol.({ref, Node.execute(node, sql, params, timeout: 10_000)})
          {:cont, :ok}

        {ref, {:transaction, statements}} ->
          protocol.({ref, Node.transaction(node, statements, timeout: 10_000)})
          {:cont, :ok}

        {ref, {:query, sql, params}} ->
          protocol.({ref, Node.query(node, sql, params, timeout: 10_000)})
          {:cont, :ok}

        {ref, :status} ->
          protocol.({ref, Node.status(node, 10_000)})
          {:cont, :ok}

        {ref, :synchronize} ->
          protocol.({ref, Node.synchronize(node, 10_000)})
          {:cont, :ok}

        {ref, :stop} ->
          protocol.({ref, Node.close(node)})
          {:halt, :ok}
      end
    end)

  {:error, error} ->
    protocol.({:startup_error, error})
    System.halt(2)
end
