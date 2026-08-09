defmodule Corrosionex.Node do
  @moduledoc """
  Supervised owner for one embedded Corrosion replica.

  Startup waits for native SQLite/CR-SQLite and QUIC readiness. The opaque NIF
  resource is owned by this GenServer and monitors it; abrupt owner death asks
  the dedicated native owner thread to cancel even when `terminate/2` is skipped.
  Long native waits are dirty-I/O NIFs and do not occupy normal BEAM schedulers.

  A normal close is idempotent. An `:unrecoverable` shutdown error means the
  native owner exceeded its bound; ordinary supervision must not be treated as
  proof that the old writer was killed.
  """

  use GenServer

  alias Corrosionex.{
    Commit,
    Config,
    Diagnostics,
    Error,
    FatalPolicy,
    Native,
    Result,
    SQL,
    Telemetry
  }

  @typedoc "A GenServer name accepted by OTP."
  @type name :: GenServer.name()
  @type option :: {:name, name()} | {:config, Config.t()}

  @doc "Starts a replica owner and waits for explicit native readiness."
  @spec start_link(Config.t() | [option()]) :: GenServer.on_start()
  def start_link(%Config{} = config), do: start_link(config: config)

  def start_link(options) when is_list(options) do
    {name, options} = Keyword.pop(options, :name)
    GenServer.start_link(__MODULE__, options, name_option(name))
  end

  @doc "Returns the current bounded local lifecycle snapshot."
  @spec status(GenServer.server(), timeout()) :: {:ok, Diagnostics.t()} | {:error, Error.t()}
  def status(node, timeout \\ 5_000),
    do:
      Telemetry.span(:status, fn -> GenServer.call(node, {:status, timeout}, timeout + 1_000) end)

  @doc "Executes exactly one bounded read-only statement."
  def query(node, sql, params \\ [], options \\ []) do
    timeout = Keyword.get(options, :timeout, 5_000)

    Telemetry.span(:query, fn ->
      GenServer.call(node, {:query, sql, params, options}, timeout + 1_000)
    end)
  end

  @doc "Executes exactly one mutation through Corrosion's broadcastable write path."
  def execute(node, sql, params \\ [], options \\ []) do
    timeout = Keyword.get(options, :timeout, 5_000)

    Telemetry.span(:execute, fn ->
      GenServer.call(node, {:execute, sql, params, options}, timeout + 1_000)
    end)
  end

  @doc "Executes a bounded ordered statement list in one Corrosion transaction."
  def transaction(node, statements, options \\ []) do
    timeout = Keyword.get(options, :timeout, 5_000)

    Telemetry.span(:transaction, fn ->
      GenServer.call(node, {:transaction, statements, options}, timeout + 1_000)
    end)
  end

  @doc "Returns a pull-based bounded stream owned by the calling process."
  def stream(node, sql, params \\ [], options \\ []) do
    timeout = Keyword.get(options, :timeout, 5_000)

    with {:ok, cursor} <-
           Telemetry.span(:stream_open, fn ->
             GenServer.call(node, {:stream_open, self(), sql, params, options}, timeout + 1_000)
           end) do
      {:ok,
       Stream.resource(
         fn -> {cursor, false, timeout} end,
         &stream_next/1,
         fn {cursor, _done, _timeout} -> Native.stream_close(cursor) end
       )}
    end
  end

  @doc "Applies additive Corrosion schema SQL."
  def apply_schema(node, schema) do
    Telemetry.span(:schema, fn ->
      GenServer.call(node, {:apply_schema, List.wrap(schema)}, 30_000)
    end)
  end

  @doc "Reloads all configured additive schema files."
  def reload_schema(node),
    do: Telemetry.span(:schema_reload, fn -> GenServer.call(node, :reload_schema, 30_000) end)

  @doc "Creates and atomically publishes a verified fresh-identity reseed snapshot."
  def backup(node, path, timeout \\ 30_000)

  def backup(node, path, timeout) when is_binary(path) and is_integer(timeout) and timeout > 0,
    do:
      Telemetry.span(:backup, fn ->
        GenServer.call(node, {:backup, Path.expand(path), timeout}, timeout + 1_000)
      end)

  def backup(_node, _path, _timeout),
    do:
      {:error, %Error{category: :invalid_config, message: "backup path and timeout are invalid"}}

  @doc "Requests a bounded SWIM rejoin so normal Corrosion synchronization can refresh peers."
  def synchronize(node, timeout \\ 5_000)

  def synchronize(node, timeout) when is_integer(timeout) and timeout > 0,
    do:
      Telemetry.span(:synchronize, fn ->
        GenServer.call(node, {:synchronize, timeout}, timeout + 1_000)
      end)

  def synchronize(_node, _timeout),
    do:
      {:error, %Error{category: :invalid_config, message: "synchronize timeout must be positive"}}

  @doc "Returns `:ok` once native shutdown and owner-thread join complete."
  @spec close(GenServer.server(), timeout()) :: :ok | {:error, Error.t()}
  def close(node, timeout \\ 15_000) do
    Telemetry.span(:close, fn -> GenServer.call(node, :close, timeout) end)
  catch
    :exit, {:noproc, _} -> :ok
  end

  @doc "Alias for `close/2` suitable for explicit lifecycle code."
  @spec stop(GenServer.server(), timeout()) :: :ok | {:error, Error.t()}
  def stop(node, timeout \\ 15_000), do: close(node, timeout)

  @doc "Returns deterministic native resource counters for lifecycle assertions."
  @spec native_counters() :: map()
  def native_counters, do: Native.native_counters()

  def child_spec(%Config{} = config), do: child_spec(config: config)

  def child_spec(options) do
    config = Keyword.fetch!(options, :config)
    name = Keyword.get(options, :name)

    %{
      id: name || {__MODULE__, Path.expand(config.path)},
      start: {__MODULE__, :start_link, [options]},
      restart: :permanent,
      shutdown: config.shutdown_timeout + 5_000,
      type: :worker
    }
  end

  @impl true
  def init(options) do
    with %Config{} = config <- Keyword.fetch!(options, :config),
         {:ok, native_config} <- Config.to_native(config),
         {:ok, {resource, ready}} <- native_open(native_config) do
      Telemetry.lifecycle(:start, ready.actor_id, :ready)
      {:ok, %{resource: resource, ready: ready, config: config, closed?: false}}
    else
      {:error, %Error{} = error} -> {:stop, error}
      :error -> {:stop, Error.invalid_config("config is required")}
    end
  end

  @impl true
  def handle_call({:status, timeout}, _from, state) do
    reply =
      case Native.node_status(state.resource, timeout) do
        {:ok, native} -> {:ok, diagnostics(native)}
        {:error, {category, message}} -> Error.from_native(category, message)
      end

    {:reply, reply, state}
  end

  def handle_call({:backup, path, timeout}, _from, state) do
    case Native.node_backup(state.resource, path, timeout) do
      {:ok, backup} -> {:reply, {:ok, backup}, state}
      {:error, {category, message}} -> {:reply, Error.from_native(category, message), state}
    end
  end

  def handle_call({:synchronize, timeout}, _from, state) do
    case Native.node_synchronize(state.resource, min(timeout, state.config.command_timeout)) do
      {:ok, _} -> {:reply, :ok, state}
      {:error, {category, message}} -> {:reply, Error.from_native(category, message), state}
    end
  end

  def handle_call({:query, sql, params, options}, _from, state) do
    with {:ok, statement} <- SQL.statement(sql, params, state.config),
         {:ok, max_rows} <- bounded_option(options, :max_rows, state.config.max_rows),
         {:ok, max_bytes} <- bounded_option(options, :max_bytes, state.config.max_result_bytes),
         timeout <- operation_timeout(options, state.config),
         {:ok, native} <-
           Native.node_query(state.resource, statement, timeout, max_rows, max_bytes) do
      result = %Result{
        columns: native.columns,
        rows: SQL.decode_rows(native.rows),
        row_count: length(native.rows),
        bytes: native.bytes,
        elapsed_us: native.elapsed_us
      }

      {:reply, {:ok, result}, state}
    else
      {:error, {category, message}} -> {:reply, Error.from_native(category, message), state}
      {:error, %Error{} = error} -> {:reply, {:error, error}, state}
    end
  end

  def handle_call({:execute, sql, params, options}, _from, state) do
    with {:ok, statement} <- SQL.statement(sql, params, state.config) do
      execute_statements([statement], options, state)
    else
      {:error, %Error{} = error} -> {:reply, {:error, error}, state}
    end
  end

  def handle_call({:transaction, statements, options}, _from, state) do
    with {:ok, statements} <- SQL.statements(statements, state.config) do
      execute_statements(statements, options, state)
    else
      {:error, %Error{} = error} -> {:reply, {:error, error}, state}
    end
  end

  def handle_call({:stream_open, owner, sql, params, options}, _from, state) do
    with {:ok, statement} <- SQL.statement(sql, params, state.config),
         {:ok, batch_rows} <- bounded_option(options, :batch_rows, state.config.stream_batch_rows),
         {:ok, max_bytes} <- bounded_option(options, :max_bytes, state.config.max_result_bytes),
         timeout <- operation_timeout(options, state.config),
         {:ok, cursor} <-
           Native.node_stream_open(
             state.resource,
             owner,
             statement,
             timeout,
             batch_rows,
             max_bytes
           ) do
      {:reply, {:ok, cursor}, state}
    else
      {:error, {category, message}} -> {:reply, Error.from_native(category, message), state}
      {:error, %Error{} = error} -> {:reply, {:error, error}, state}
    end
  end

  def handle_call({:apply_schema, statements}, _from, state) do
    case validate_schema_statements(statements, state.config) do
      {:ok, statements} ->
        case Native.node_apply_schema(state.resource, statements) do
          {:ok, _} -> {:reply, :ok, state}
          {:error, {category, message}} -> {:reply, Error.from_native(category, message), state}
        end

      {:error, %Error{} = error} ->
        {:reply, {:error, error}, state}
    end
  end

  def handle_call(:reload_schema, _from, state) do
    result =
      Enum.reduce_while(state.config.schema_paths, {:ok, []}, fn path, {:ok, output} ->
        case File.read(path) do
          {:ok, sql} ->
            {:cont, {:ok, [sql | output]}}

          {:error, reason} ->
            {:halt,
             {:error,
              %Error{
                category: :schema,
                message: "could not read schema file: #{:file.format_error(reason)}"
              }}}
        end
      end)

    case result do
      {:ok, statements} -> handle_call({:apply_schema, Enum.reverse(statements)}, nil, state)
      {:error, error} -> {:reply, {:error, error}, state}
    end
  end

  def handle_call(:close, _from, %{closed?: true} = state), do: {:stop, :normal, :ok, state}

  def handle_call(:close, _from, state) do
    case Native.node_close(state.resource) do
      {:ok, _result} ->
        {:stop, :normal, :ok, %{state | closed?: true}}

      {:error, {category, message}} ->
        {:error, error} = translated = Error.from_native(category, message)

        if error.category in [:fatal, :unrecoverable],
          do: FatalPolicy.invoke(state.config.fatal_policy, error)

        {:reply, translated, state}
    end
  end

  @impl true
  def terminate(_reason, %{resource: resource, ready: ready, closed?: false}) do
    _ = Native.node_close(resource)
    Telemetry.lifecycle(:stop, ready.actor_id, :stopped)
    :ok
  end

  def terminate(_reason, %{ready: ready}) do
    Telemetry.lifecycle(:stop, ready.actor_id, :stopped)
    :ok
  end

  def terminate(_reason, _state), do: :ok

  defp execute_statements(statements, options, state) do
    timeout = operation_timeout(options, state.config)

    case Native.node_execute(state.resource, statements, timeout) do
      {:ok, native} ->
        commit = %Commit{
          actor_id: native.actor_id,
          version: native.version,
          affected_rows: native.affected_rows
        }

        {:reply, {:ok, commit}, state}

      {:error, {category, message}} ->
        {:reply, Error.from_native(category, message), state}
    end
  end

  defp validate_schema_statements(statements, config) do
    cond do
      statements == [] ->
        {:error, %Error{category: :schema, message: "schema SQL is empty"}}

      length(statements) > config.max_statements ->
        {:error,
         %Error{category: :schema, message: "schema statement count exceeds configured limit"}}

      not Enum.all?(statements, &(is_binary(&1) and byte_size(&1) <= config.max_sql_bytes)) ->
        {:error, %Error{category: :schema, message: "invalid or oversized schema SQL"}}

      true ->
        {:ok, statements}
    end
  end

  defp stream_next({_cursor, true, _timeout} = state), do: {:halt, state}

  defp stream_next({cursor, false, timeout}) do
    case Telemetry.span(:stream_fetch, fn -> Native.stream_fetch(cursor, timeout) end) do
      {:ok, native} ->
        rows = SQL.decode_rows(native.rows)
        state = {cursor, native.done, timeout}
        if rows == [] and native.done, do: {:halt, state}, else: {rows, state}

      {:error, {category, message}} ->
        {:error, error} = Error.from_native(category, message)
        raise error
    end
  end

  defp bounded_option(options, key, maximum) do
    case Keyword.get(options, key, maximum) do
      value when is_integer(value) and value > 0 and value <= maximum -> {:ok, value}
      _ -> {:error, %Error{category: :invalid_sql, message: "#{key} exceeds configured limit"}}
    end
  end

  defp operation_timeout(options, config) do
    case Keyword.get(options, :timeout, config.command_timeout) do
      timeout when is_integer(timeout) and timeout > 0 -> min(timeout, config.command_timeout)
      _ -> config.command_timeout
    end
  end

  defp native_open(config) do
    case Native.node_open(config) do
      {:ok, {_resource, _ready} = success} -> {:ok, success}
      {:error, {category, message}} -> Error.from_native(category, message)
    end
  end

  defp diagnostics(native) do
    %Diagnostics{
      state: lifecycle(native.state),
      actor_id: native.actor_id,
      cluster_id: native.cluster_id,
      peer_address: native.peer_address,
      members: native.members,
      gaps: native.gaps,
      queues: %{commands: native.queue_size, p99_lag_seconds: native.p99_lag},
      fatal: native.fatal || if(native.critical_task_exited, do: "critical native task exited"),
      resources: %{queue_capacity: native.queue_capacity}
    }
  end

  defp lifecycle("starting"), do: :starting
  defp lifecycle("ready"), do: :ready
  defp lifecycle("closing"), do: :closing
  defp lifecycle("closed"), do: :stopped
  defp lifecycle("fatal"), do: :fatal
  defp lifecycle("unrecoverable"), do: :unrecoverable
  defp lifecycle(_), do: :fatal

  defp name_option(nil), do: []
  defp name_option(name), do: [name: name]
end
