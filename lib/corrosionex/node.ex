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

  alias Corrosionex.{Config, Diagnostics, Error, Native}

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
    do: GenServer.call(node, {:status, timeout}, timeout + 1_000)

  @doc "Returns `:ok` once native shutdown and owner-thread join complete."
  @spec close(GenServer.server(), timeout()) :: :ok | {:error, Error.t()}
  def close(node, timeout \\ 15_000) do
    GenServer.call(node, :close, timeout)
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

  def handle_call(:close, _from, %{closed?: true} = state), do: {:stop, :normal, :ok, state}

  def handle_call(:close, _from, state) do
    case Native.node_close(state.resource) do
      {:ok, _result} -> {:stop, :normal, :ok, %{state | closed?: true}}
      {:error, {category, message}} -> {:reply, Error.from_native(category, message), state}
    end
  end

  @impl true
  def terminate(_reason, %{resource: resource, closed?: false}) do
    _ = Native.node_close(resource)
    :ok
  end

  def terminate(_reason, _state), do: :ok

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
      peer_address: native.peer_address,
      fatal: native.fatal,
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
