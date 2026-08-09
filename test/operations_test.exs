defmodule Corrosionex.OperationsTest do
  use ExUnit.Case, async: false

  alias Corrosionex.{Config, Error, Node, Result, TestIsolation}

  @schema "CREATE TABLE ops_items (id TEXT NOT NULL PRIMARY KEY, value TEXT);"

  setup do
    previous = Process.flag(:trap_exit, true)
    on_exit(fn -> Process.flag(:trap_exit, previous) end)
    :ok
  end

  test "telemetry has bounded operation metadata and no SQL values or transport secrets" do
    parent = self()
    id = {:operations, make_ref()}

    :ok =
      :telemetry.attach_many(
        id,
        Corrosionex.Telemetry.events(),
        &__MODULE__.handle_telemetry/4,
        parent
      )

    on_exit(fn -> :telemetry.detach(id) end)
    config = config!("telemetry")
    {:ok, node} = Node.start_link(config)
    assert :ok = Node.apply_schema(node, @schema)

    assert {:ok, _} =
             Node.execute(node, "INSERT INTO ops_items VALUES (?, ?)", [
               "id",
               "SUPER-SECRET-VALUE"
             ])

    assert {:ok, %Result{rows: [["SUPER-SECRET-VALUE"]]}} =
             Node.query(node, "SELECT value FROM ops_items WHERE id = ?", ["id"])

    assert :ok = Node.close(node)
    events = drain_telemetry([])
    assert Enum.any?(events, &match?({[:corrosionex, :node, :start], _, _}, &1))

    assert Enum.any?(
             events,
             &match?({[:corrosionex, :command, :stop], _, %{operation: :execute}}, &1)
           )

    assert Enum.any?(events, &match?({[:corrosionex, :node, :stop], _, _}, &1))
    inspected = inspect(events)
    refute inspected =~ "SUPER-SECRET-VALUE"
    refute inspected =~ "INSERT INTO"
    refute inspected =~ config.path
  end

  test "backup is verified, restore is stopped-only, and reseed gets a fresh actor" do
    dir = TestIsolation.tmp_dir!("backup")
    config = %Config{config!("backup-source") | cluster_id: 19}
    backup = Path.join(dir, "snapshot.db")
    {:ok, node} = Node.start_link(config)
    assert :ok = Node.apply_schema(node, @schema)

    assert {:ok, _} =
             Node.execute(node, "INSERT INTO ops_items VALUES (?, ?)", ["saved", "state"])

    assert {:ok, %{source_actor_id: source_actor, restore_identity: "fresh", bytes: bytes}} =
             Node.backup(node, backup)

    assert bytes > 0
    assert File.regular?(backup)
    assert {:error, %Error{category: :already_open}} = Corrosionex.restore(config, backup)
    assert :ok = Node.close(node)

    assert {:ok, %{identity: "fresh"}} = Corrosionex.restore(config, backup)
    assert {:ok, restored} = Node.start_link(config)
    assert {:ok, %{cluster_id: 19, actor_id: restored_actor}} = Node.status(restored)
    refute restored_actor == source_actor

    assert {:ok, %Result{rows: [["saved", "state"]]}} =
             Node.query(restored, "SELECT id, value FROM ops_items")

    assert :ok = Node.close(restored)

    corrupt = Path.join(dir, "corrupt.db")
    File.write!(corrupt, "not a sqlite database")
    assert {:error, %Error{category: :restore}} = Corrosionex.restore(config, corrupt)
  end

  test "three sibling replicas and repeated lifecycle return native resources to baseline" do
    nodes =
      Enum.map(1..3, fn index ->
        {:ok, node} = Node.start_link(config!("capacity-#{index}"))
        assert :ok = Node.apply_schema(node, @schema)

        assert {:ok, _} =
                 Node.execute(node, "INSERT INTO ops_items VALUES (?, ?)", ["#{index}", "ok"])

        node
      end)

    assert %{owners: 3, running: 3, resources: 3} = Node.native_counters()
    Enum.each(nodes, &Node.close/1)
    assert_eventually_baseline()

    for index <- 1..7 do
      {:ok, node} = Node.start_link(config!("soak-#{index}"))
      assert :ok = Node.apply_schema(node, @schema)
      assert {:ok, _} = Node.query(node, "SELECT COUNT(*) FROM ops_items")
      assert :ok = Node.close(node)
      assert_eventually_baseline()
    end
  end

  test "fatal policy remains application controlled" do
    error = %Error{category: :unrecoverable, message: "stalled"}
    assert :ok = Corrosionex.FatalPolicy.invoke(:report, error)
    assert :ok = Corrosionex.FatalPolicy.invoke({__MODULE__, :policy_callback, [self()]}, error)
    assert_receive {:fatal_policy, ^error}
  end

  test "coexists with Exqlite against a disjoint database file" do
    dir = TestIsolation.tmp_dir!("coexist")
    {:ok, sqlite} = Exqlite.Sqlite3.open(Path.join(dir, "other.db"))

    assert :ok =
             Exqlite.Sqlite3.execute(
               sqlite,
               "CREATE TABLE local_only (id INTEGER PRIMARY KEY, value TEXT)"
             )

    assert :ok = Exqlite.Sqlite3.execute(sqlite, "INSERT INTO local_only VALUES (1, 'other')")

    {:ok, node} = Node.start_link(config!("coexist-corrosion"))
    assert :ok = Node.apply_schema(node, @schema)

    assert {:ok, _} =
             Node.execute(node, "INSERT INTO ops_items VALUES (?, ?)", ["corrosion", "separate"])

    assert {:ok, %Result{rows: [["separate"]]}} = Node.query(node, "SELECT value FROM ops_items")
    assert :ok = Node.close(node)
    assert :ok = Exqlite.Sqlite3.close(sqlite)
    assert_eventually_baseline()
  end

  def policy_callback(error, receiver) do
    send(receiver, {:fatal_policy, error})
    :ok
  end

  def handle_telemetry(event, measurements, metadata, parent) do
    send(parent, {:telemetry, event, measurements, metadata})
  end

  defp drain_telemetry(output) do
    receive do
      {:telemetry, event, measurements, metadata} ->
        drain_telemetry([{event, measurements, metadata} | output])
    after
      0 -> Enum.reverse(output)
    end
  end

  defp config!(name) do
    %Config{
      path: Path.join(TestIsolation.tmp_dir!(name), "node.db"),
      bind: "127.0.0.1:0",
      trusted_overlay: true,
      cache_size_kib: 65_536
    }
  end

  defp assert_eventually_baseline(attempts \\ 200)

  defp assert_eventually_baseline(0),
    do:
      assert(
        Map.take(Node.native_counters(), [
          :resources,
          :owners,
          :running,
          :closing,
          :cursors,
          :reservations
        ]) == %{resources: 0, owners: 0, running: 0, closing: 0, cursors: 0, reservations: 0}
      )

  defp assert_eventually_baseline(attempts) do
    counters = Node.native_counters()
    keys = [:resources, :owners, :running, :closing, :cursors, :reservations]

    if Enum.all?(keys, &(counters[&1] == 0)) do
      :ok
    else
      receive do
      after
        10 -> assert_eventually_baseline(attempts - 1)
      end
    end
  end
end
