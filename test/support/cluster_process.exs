defmodule Corrosionex.ClusterProcess do
  @moduledoc false
  @prefix "CORROSIONEX:"

  defstruct [:port, :name, :dir, :bind]

  def start!(name, options) do
    executable = System.find_executable("elixir") || raise "elixir executable not found"
    bind = Keyword.fetch!(options, :bind)
    dir = Keyword.fetch!(options, :dir)
    bootstrap = Keyword.get(options, :bootstrap, [])

    env = [
      {~c"MIX_ENV", ~c"test"},
      {~c"CORROSIONEX_DB", Path.join(dir, "node.db") |> String.to_charlist()},
      {~c"CORROSIONEX_BIND", String.to_charlist(bind)},
      {~c"CORROSIONEX_ADVERTISE", String.to_charlist(bind)},
      {~c"CORROSIONEX_BOOTSTRAP", bootstrap |> Enum.join(",") |> String.to_charlist()},
      {~c"CORROSIONEX_CLUSTER_ID",
       Keyword.get(options, :cluster_id, 0) |> Integer.to_string() |> String.to_charlist()}
    ]

    port =
      Port.open({:spawn_executable, executable}, [
        :binary,
        :exit_status,
        :stderr_to_stdout,
        {:line, 65_536},
        args: ["-S", "mix", "run", "test/support/cluster_child.exs"],
        cd: File.cwd!(),
        env: env
      ])

    process = %__MODULE__{port: port, name: name, dir: dir, bind: bind}

    case await(
           process,
           fn
             {:ready, {:ok, status}} -> {:ok, status}
             {:startup_error, error} -> {:error, error}
             _ -> :skip
           end,
           30_000
         ) do
      {:ok, _status} -> process
      {:error, error} -> raise "child #{name} failed startup: #{inspect(error)}"
    end
  end

  def call(%__MODULE__{} = process, command, timeout \\ 15_000) do
    ref = make_ref()
    payload = {ref, command} |> :erlang.term_to_binary() |> Base.encode64()
    true = Port.command(process.port, payload <> "\n")

    await(
      process,
      fn
        {^ref, response} -> {:ok, response}
        _ -> :skip
      end,
      timeout
    )
  end

  def stop(%__MODULE__{} = process) do
    if Port.info(process.port) do
      _ = call(process, :stop, 15_000)
      await_exit(process.port, 5_000)
    end

    :ok
  catch
    :error, :badarg -> :ok
  end

  defp await(process, matcher, timeout) do
    deadline = System.monotonic_time(:millisecond) + timeout
    await_loop(process, matcher, deadline, [])
  end

  defp await_loop(process, matcher, deadline, output) do
    remaining = max(deadline - System.monotonic_time(:millisecond), 0)

    receive do
      {port, {:data, {:eol, line}}} when port == process.port ->
        case decode_line(line) do
          {:ok, term} ->
            case matcher.(term) do
              :skip -> await_loop(process, matcher, deadline, output)
              result -> result
            end

          :plain ->
            await_loop(process, matcher, deadline, [line | output])
        end

      {port, {:data, {:noeol, line}}} when port == process.port ->
        await_loop(process, matcher, deadline, [line | output])

      {port, {:exit_status, status}} when port == process.port ->
        {:error,
         {:child_exit, process.name, status, output |> Enum.reverse() |> IO.iodata_to_binary()}}
    after
      remaining ->
        {:error, {:timeout, process.name, output |> Enum.reverse() |> IO.iodata_to_binary()}}
    end
  end

  defp decode_line(line) do
    case line do
      <<@prefix, encoded::binary>> ->
        {:ok, encoded |> Base.decode64!() |> :erlang.binary_to_term()}

      _ ->
        :plain
    end
  end

  defp await_exit(port, timeout) do
    receive do
      {^port, {:exit_status, _status}} -> :ok
    after
      timeout ->
        Port.close(port)
        :ok
    end
  end
end
