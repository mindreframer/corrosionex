defmodule Corrosionex.ClusterConformanceTest do
  use ExUnit.Case, async: false

  alias Corrosionex.{ClusterProcess, TestIsolation}

  @schema "CREATE TABLE cluster_items (id TEXT NOT NULL PRIMARY KEY, value TEXT, revision INTEGER NOT NULL DEFAULT 0);"

  test "independent BEAMs converge over real UDP/QUIC through join, restart, fresh identity, and healing" do
    root = TestIsolation.tmp_dir!("multi-beam")
    a_dir = prepare_dir(root, "a")
    b_dir = prepare_dir(root, "b")
    a_bind = endpoint!()
    b_bind = endpoint!()

    a = ClusterProcess.start!(:a, dir: a_dir, bind: a_bind, bootstrap: [b_bind])
    b = ClusterProcess.start!(:b, dir: b_dir, bind: b_bind, bootstrap: [dns_endpoint(a_bind)])
    processes = :cleanup
    track(processes, :a, a)
    track(processes, :b, b)

    assert {:ok, :ok} = ClusterProcess.call(a, {:apply_schema, @schema})
    assert {:ok, :ok} = ClusterProcess.call(b, {:apply_schema, @schema})
    await_members!([a, b], 1)
    assert {:ok, :ok} = ClusterProcess.call(a, :synchronize)
    assert {:ok, :ok} = ClusterProcess.call(b, :synchronize)

    assert {:ok, {:ok, %{version: version_a}}} =
             ClusterProcess.call(
               a,
               {:execute, "INSERT INTO cluster_items (id, value) VALUES (?, ?)", ["a", "from-a"]}
             )

    assert is_integer(version_a)

    assert {:ok, {:ok, %{version: version_b}}} =
             ClusterProcess.call(
               b,
               {:execute, "INSERT INTO cluster_items (id, value) VALUES (?, ?)", ["b", "from-b"]}
             )

    assert is_integer(version_b)

    assert {:ok, {:ok, %{version: transaction_version}}} =
             ClusterProcess.call(a, {
               :transaction,
               [
                 {"INSERT INTO cluster_items (id, value) VALUES (?, ?)", ["tx-1", "one"]},
                 {"INSERT INTO cluster_items (id, value) VALUES (?, ?)", ["tx-2", "two"]}
               ]
             })

    assert is_integer(transaction_version)
    expected = [["a", "from-a"], ["b", "from-b"], ["tx-1", "one"], ["tx-2", "two"]]
    await_rows!([a, b], expected)

    actor_before = actor_id!(b)
    assert :ok = ClusterProcess.stop(b)

    assert {:ok, {:ok, _}} =
             ClusterProcess.call(
               a,
               {:execute, "INSERT INTO cluster_items (id, value) VALUES (?, ?)",
                ["offline", "catch-up"]}
             )

    b = ClusterProcess.start!(:b_restart, dir: b_dir, bind: b_bind, bootstrap: [a_bind])
    track(processes, :b_restart, b)
    assert actor_id!(b) == actor_before
    assert {:ok, :ok} = ClusterProcess.call(b, {:apply_schema, @schema})
    recovered = Enum.sort(expected ++ [["offline", "catch-up"]])
    await_rows!([a, b], recovered)

    c_dir = prepare_dir(root, "c")
    c = ClusterProcess.start!(:c_late, dir: c_dir, bind: endpoint!(), bootstrap: [a_bind])
    track(processes, :c, c)
    assert {:ok, :ok} = ClusterProcess.call(c, {:apply_schema, @schema})
    await_rows!([a, b, c], recovered)

    assert :ok = ClusterProcess.stop(b)
    File.rm_rf!(b_dir)
    File.mkdir_p!(b_dir)
    b = ClusterProcess.start!(:b_fresh, dir: b_dir, bind: b_bind, bootstrap: [a_bind])
    track(processes, :b_fresh, b)
    refute actor_id!(b) == actor_before
    assert {:ok, :ok} = ClusterProcess.call(b, {:apply_schema, @schema})
    await_rows!([a, b, c], recovered)

    isolated_dir = prepare_dir(root, "isolated")
    isolated_bind = endpoint!()

    isolated =
      ClusterProcess.start!(:isolated, dir: isolated_dir, bind: isolated_bind, bootstrap: [])

    track(processes, :isolated, isolated)
    assert {:ok, :ok} = ClusterProcess.call(isolated, {:apply_schema, @schema})

    assert {:ok, {:ok, _}} =
             ClusterProcess.call(
               isolated,
               {:execute, "INSERT INTO cluster_items (id, value) VALUES (?, ?)",
                ["conflict", "isolated"]}
             )

    assert {:ok, {:ok, _}} =
             ClusterProcess.call(
               a,
               {:execute, "INSERT INTO cluster_items (id, value) VALUES (?, ?)",
                ["conflict", "connected"]}
             )

    assert {:ok, {:ok, _}} =
             ClusterProcess.call(
               a,
               {:execute, "UPDATE cluster_items SET value = ? WHERE id = ?",
                ["connected-final", "conflict"]}
             )

    assert :ok = ClusterProcess.stop(isolated)

    isolated =
      ClusterProcess.start!(:healed, dir: isolated_dir, bind: isolated_bind, bootstrap: [a_bind])

    track(processes, :healed, isolated)
    assert {:ok, :ok} = ClusterProcess.call(isolated, {:apply_schema, @schema})

    await_equal_conflict!([a, b, c, isolated], "connected-final")
  end

  defp actor_id!(process) do
    assert {:ok, {:ok, %{actor_id: actor_id}}} = ClusterProcess.call(process, :status)
    actor_id
  end

  defp await_members!(processes, count) do
    await!(
      fn ->
        Enum.all?(processes, fn process ->
          match?(
            {:ok, {:ok, %{members: members}}} when length(members) >= count,
            ClusterProcess.call(process, :status)
          )
        end)
      end,
      20_000,
      "membership did not form"
    )
  end

  defp await_rows!(processes, expected) do
    await!(
      fn ->
        Enum.all?(processes, fn process ->
          match?(
            {:ok, {:ok, %{rows: ^expected}}},
            ClusterProcess.call(
              process,
              {:query, "SELECT id, value FROM cluster_items ORDER BY id", []}
            )
          )
        end)
      end,
      30_000,
      "replicas did not converge to expected rows"
    )
  end

  defp await_equal_conflict!(processes, expected) do
    await!(
      fn ->
        values =
          Enum.map(processes, fn process ->
            case ClusterProcess.call(
                   process,
                   {:query, "SELECT value FROM cluster_items WHERE id = ?", ["conflict"]}
                 ) do
              {:ok, {:ok, %{rows: [[value]]}}} -> value
              _ -> nil
            end
          end)

        values != [] and Enum.all?(values, &(&1 == expected))
      end,
      30_000,
      "concurrent CR-SQLite cell values did not converge"
    )
  end

  defp await!(condition, timeout, message) do
    deadline = System.monotonic_time(:millisecond) + timeout
    await_loop(condition, deadline, message)
  end

  defp await_loop(condition, deadline, message) do
    if condition.() do
      :ok
    else
      if System.monotonic_time(:millisecond) >= deadline do
        flunk(message)
      else
        receive do
        after
          50 -> await_loop(condition, deadline, message)
        end
      end
    end
  end

  defp endpoint! do
    {_ip, port} = TestIsolation.reserve_udp_endpoint!()
    "127.0.0.1:#{port}"
  end

  defp dns_endpoint(bind), do: String.replace_prefix(bind, "127.0.0.1", "localhost")

  defp prepare_dir(root, name) do
    path = Path.join(root, name)
    File.mkdir_p!(path)
    path
  end

  defp track(_cleanup, _key, process) do
    on_exit(fn -> ClusterProcess.stop(process) end)
    :ok
  end
end
