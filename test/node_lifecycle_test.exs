defmodule Corrosionex.NodeLifecycleTest do
  use ExUnit.Case, async: false

  alias Corrosionex.{Config, Error, Node, TestIsolation}

  setup do
    previous = Process.flag(:trap_exit, true)
    on_exit(fn -> Process.flag(:trap_exit, previous) end)
    assert_eventually_baseline()
    :ok
  end

  test "starts ready on a dedicated native owner and closes idempotently" do
    config = config!("ready")
    name = unique_name()
    assert {:ok, pid} = Node.start_link(config: config, name: name)
    assert Process.whereis(name) == pid
    assert {:ok, status} = Node.status(name)
    assert status.state == :ready
    assert is_binary(status.actor_id)
    assert status.peer_address =~ ":"
    assert %{owners: 1, running: 1, resources: 1} = Node.native_counters()
    assert :ok = Node.close(name)
    assert :ok = Node.close(name)
    assert_eventually_baseline()
  end

  test "rejects insecure and malformed configuration before native startup" do
    config = %Config{path: Path.join(TestIsolation.tmp_dir!("invalid"), "node.db"), bind: "bad"}
    assert {:error, %Error{category: :invalid_config}} = Node.start_link(config)
    assert_eventually_baseline()
  end

  test "rejects duplicate canonical paths and fixed addresses deterministically" do
    config = config!("collision", fixed?: true)
    assert {:ok, first} = Node.start_link(config)

    assert {:error, %Error{category: :already_open}} =
             Node.start_link(%{
               config
               | bind: endpoint_string(TestIsolation.reserve_udp_endpoint!())
             })

    other_path = Path.join(TestIsolation.tmp_dir!("other"), "node.db")

    assert {:error, %Error{category: :already_open}} =
             Node.start_link(%{config | path: other_path})

    assert :ok = Node.close(first)
    assert_eventually_baseline()
  end

  test "failed partial startup reclaims path, owner, and reservation" do
    dir = TestIsolation.tmp_dir!("occupied")
    {:ok, socket} = :gen_udp.open(0, [:binary, ip: {127, 0, 0, 1}, active: false])
    {:ok, port} = :inet.port(socket)

    config = %Config{
      path: Path.join(dir, "node.db"),
      bind: "127.0.0.1:#{port}",
      trusted_overlay: true
    }

    assert {:error, %Error{category: :native}} = Node.start_link(config)
    :ok = :gen_udp.close(socket)
    assert_eventually_baseline()

    assert {:ok, node} = Node.start_link(config)
    assert :ok = Node.close(node)
  end

  test "persists configured cluster identity across a preserved restart" do
    config = %{config!("cluster-id") | cluster_id: 42}
    assert {:ok, node} = Node.start_link(config)
    assert {:ok, %{cluster_id: 42}} = Node.status(node)
    actor = Node.status(node) |> elem(1) |> Map.fetch!(:actor_id)
    assert :ok = Node.close(node)
    assert {:ok, restarted} = Node.start_link(config)
    assert {:ok, %{cluster_id: 42, actor_id: ^actor}} = Node.status(restarted)
    assert :ok = Node.close(restarted)
  end

  test "abrupt owner death triggers resource monitor cancellation" do
    assert {:ok, node} = Node.start_link(config!("owner-death"))
    Process.unlink(node)
    monitor = Process.monitor(node)
    Process.exit(node, :kill)
    assert_receive {:DOWN, ^monitor, :process, ^node, :killed}, 1_000
    assert_eventually_baseline()
  end

  test "a supervisor can terminate and safely restart after native quiescence" do
    config = config!("supervisor")
    child = Supervisor.child_spec({Node, config}, id: :replica)
    assert {:ok, supervisor} = Supervisor.start_link([child], strategy: :one_for_one)
    assert [{:replica, first, :worker, [Node]}] = Supervisor.which_children(supervisor)
    assert :ok = Supervisor.terminate_child(supervisor, :replica)
    assert_eventually_baseline()
    assert {:ok, second} = Supervisor.restart_child(supervisor, :replica)
    refute first == second
    assert {:ok, %{state: :ready}} = Node.status(second)
    assert :ok = Supervisor.stop(supervisor)
    assert_eventually_baseline()
  end

  defp config!(name, options \\ []) do
    bind =
      if Keyword.get(options, :fixed?, false),
        do: endpoint_string(TestIsolation.reserve_udp_endpoint!()),
        else: "127.0.0.1:0"

    %Config{
      path: Path.join(TestIsolation.tmp_dir!(name), "node.db"),
      bind: bind,
      trusted_overlay: true,
      startup_timeout: 15_000,
      shutdown_timeout: 10_000
    }
  end

  defp endpoint_string({ip, port}), do: "#{:inet.ntoa(ip)}:#{port}"
  defp unique_name, do: :corrosionex_lifecycle_named

  defp assert_eventually_baseline(attempts \\ 200)

  defp assert_eventually_baseline(0) do
    counters = Node.native_counters()

    assert Map.take(counters, [:resources, :owners, :running, :closing, :reservations]) == %{
             resources: 0,
             owners: 0,
             running: 0,
             closing: 0,
             reservations: 0
           }
  end

  defp assert_eventually_baseline(attempts) do
    counters = Node.native_counters()

    if Enum.all?([:resources, :owners, :running, :closing, :reservations], &(counters[&1] == 0)) do
      :ok
    else
      receive do
      after
        10 -> assert_eventually_baseline(attempts - 1)
      end
    end
  end
end
