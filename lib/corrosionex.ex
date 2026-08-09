defmodule Corrosionex do
  @moduledoc """
  Embedded, eventually consistent SQLite replicas for Elixir.

  Corrosionex loads Corrosion and CR-SQLite into the BEAM as a NIF. It does not
  launch an executable, Port, HTTP service, PostgreSQL listener, or admin socket.
  A successful write is immediately visible locally, but is not a remote
  acknowledgement. Reads can be stale and healthy reachable peers converge
  eventually according to the pinned CR-SQLite conflict rules.

  A database opened by Corrosionex is engine-owned. Do not open it through Ecto,
  Exqlite, `sqlite3`, or any other writable SQLite connection while it is in use.
  """

  alias Corrosionex.{Native, Node}

  @doc "Runs one bounded read-only SQLite statement on a local replica."
  defdelegate query(node, sql, params \\ [], options \\ []), to: Node

  @doc "Runs one local broadcastable SQLite mutation."
  defdelegate execute(node, sql, params \\ [], options \\ []), to: Node

  @doc "Runs a bounded ordered statement list atomically."
  defdelegate transaction(node, statements, options \\ []), to: Node

  @doc "Creates a bounded pull-based query stream."
  defdelegate stream(node, sql, params \\ [], options \\ []), to: Node

  @doc "Applies additive Corrosion schema SQL."
  defdelegate apply_schema(node, schema), to: Node

  @doc "Reloads configured schema files."
  defdelegate reload_schema(node), to: Node

  @doc "Creates an atomically published, verified fresh-identity backup."
  defdelegate backup(node, path, timeout \\ 30_000), to: Node

  @doc "Restores a verified reseed snapshot into a stopped destination."
  def restore(%Corrosionex.Config{} = config, backup) when is_binary(backup) do
    case Native.restore_database(Path.expand(config.path), Path.expand(backup)) do
      {:ok, result} -> {:ok, result}
      {:error, {category, message}} -> Corrosionex.Error.from_native(category, message)
    end
  end

  @doc "Requests a bounded membership rejoin and synchronization refresh."
  defdelegate synchronize(node, timeout \\ 5_000), to: Node

  @doc false
  @spec native_smoke() :: {:ok, map()} | {:error, Corrosionex.Error.t()}
  def native_smoke do
    case Native.smoke() do
      {:ok, version} -> {:ok, %{nif: version, backend: :embedded}}
      {:error, category, message} -> Corrosionex.Error.from_native(category, message)
    end
  end

  @doc false
  @spec native_error() :: {:error, Corrosionex.Error.t()}
  def native_error do
    case Native.translated_error() do
      {:error, category, message} -> Corrosionex.Error.from_native(category, message)
    end
  end

  @doc false
  @spec native_contained_panic() :: {:error, Corrosionex.Error.t()}
  def native_contained_panic do
    case Native.contained_panic() do
      {:error, category, message} -> Corrosionex.Error.from_native(category, message)
    end
  end
end
