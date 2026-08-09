defmodule Corrosionex.SQLTest do
  use ExUnit.Case, async: false

  alias Corrosionex.{Commit, Config, Error, Node, Result, TestIsolation, Value}

  setup do
    previous = Process.flag(:trap_exit, true)
    on_exit(fn -> Process.flag(:trap_exit, previous) end)
    {:ok, node} = Node.start_link(config!("sql"))
    on_exit(fn -> Node.close(node) end)
    %{node: node}
  end

  test "round-trips every SQLite storage class without text/blob ambiguity", %{node: node} do
    :ok = schema(node)
    blob = Value.blob(<<0, 255, 1, 128>>)
    text = "héllo\0world"

    assert {:ok, %Commit{version: 1, affected_rows: [1]}} =
             Node.execute(
               node,
               "INSERT INTO values_test (id, int_value, real_value, text_value, blob_value, nullable) VALUES (?, ?, ?, ?, ?, ?)",
               ["row", 9_223_372_036_854_775_807, 1.25, text, blob, nil]
             )

    assert {:ok,
            %Result{
              columns: ["int_value", "real_value", "text_value", "blob_value", "nullable"],
              rows: [[9_223_372_036_854_775_807, 1.25, ^text, ^blob, nil]],
              row_count: 1
            }} =
             Node.query(
               node,
               "SELECT int_value, real_value, text_value, blob_value, nullable FROM values_test WHERE id = ?",
               ["row"]
             )
  end

  test "supports named parameters and reports no-op commits", %{node: node} do
    :ok = schema(node)

    assert {:ok, %Commit{version: 1}} =
             Node.execute(
               node,
               "INSERT INTO values_test (id, text_value) VALUES (:id, :value)",
               %{
                 id: "one",
                 value: "same"
               }
             )

    assert {:ok, %Commit{version: nil, affected_rows: [1]}} =
             Node.execute(node, "UPDATE values_test SET text_value = :value WHERE id = :id", %{
               "id" => "one",
               "value" => "same"
             })
  end

  test "rejects mutating queries and rolls back a failed statement list", %{node: node} do
    :ok = schema(node)

    assert {:error, %Error{category: :sqlite}} =
             Node.query(node, "INSERT INTO values_test (id) VALUES (?)", ["query-write"])

    assert {:error, %Error{category: :sqlite}} =
             Node.transaction(node, [
               {"INSERT INTO values_test (id, text_value) VALUES (?, ?)", ["rollback", "first"]},
               {"INSERT INTO values_test (id, text_value) VALUES (?, ?)",
                ["rollback", "duplicate"]}
             ])

    assert {:ok, %Result{rows: [[0]]}} =
             Node.query(node, "SELECT COUNT(*) FROM values_test WHERE id = ?", ["rollback"])
  end

  test "commits an ordered statement list as one origin version", %{node: node} do
    :ok = schema(node)

    assert {:ok, %Commit{version: 1, affected_rows: [1, 1]}} =
             Node.transaction(node, [
               {"INSERT INTO values_test (id, text_value) VALUES (?, ?)", ["a", "A"]},
               {"INSERT INTO values_test (id, text_value) VALUES (?, ?)", ["b", "B"]}
             ])

    assert {:ok, %Result{rows: [["a", "A"], ["b", "B"]]}} =
             Node.query(node, "SELECT id, text_value FROM values_test ORDER BY id")
  end

  test "enforces SQL, parameter, row, byte, and timeout bounds before leaks", %{node: node} do
    :ok = schema(node)

    assert {:error, %Error{category: :invalid_sql}} =
             Node.execute(node, "SELECT 1; SELECT 2")

    assert {:error, %Error{category: :invalid_sql}} =
             Node.query(node, "SELECT ?", Enum.to_list(1..1_000))

    assert {:error, %Error{category: :invalid_sql}} =
             Node.transaction(node, Enum.map(1..101, fn _ -> {"SELECT 1", []} end))

    for id <- 1..5 do
      assert {:ok, _} =
               Node.execute(node, "INSERT INTO values_test (id, text_value) VALUES (?, ?)", [
                 "r#{id}",
                 String.duplicate("x", 20)
               ])
    end

    assert {:error, %Error{category: :sqlite}} =
             Node.query(node, "SELECT id FROM values_test", [], max_rows: 2)

    assert {:error, %Error{category: :sqlite}} =
             Node.query(node, "SELECT text_value FROM values_test", [], max_bytes: 8)

    assert {:error, %Error{category: category}} =
             Node.query(
               node,
               "WITH RECURSIVE counter(x) AS (VALUES(0) UNION ALL SELECT x + 1 FROM counter LIMIT 100000000) SELECT sum(x) FROM counter",
               [],
               timeout: 5
             )

    assert category in [:sqlite, :timeout]
    assert_eventually_no_cursor()
  end

  test "streams bounded batches and cleans up on early halt", %{node: node} do
    :ok = schema(node)

    statements =
      Enum.map(1..23, fn id ->
        {"INSERT INTO values_test (id, int_value) VALUES (?, ?)", [Integer.to_string(id), id]}
      end)

    assert {:ok, %Commit{version: 1}} = Node.transaction(node, statements)

    assert {:ok, stream} =
             Node.stream(node, "SELECT int_value FROM values_test ORDER BY int_value", [],
               batch_rows: 5
             )

    assert Enum.take(stream, 7) == Enum.map(1..7, &[&1])
    assert_eventually_no_cursor()

    assert {:ok, stream} =
             Node.stream(node, "SELECT int_value FROM values_test ORDER BY int_value", [],
               batch_rows: 4
             )

    assert Enum.to_list(stream) == Enum.map(1..23, &[&1])
    assert_eventually_no_cursor()
  end

  test "stream caller death closes its native cursor", %{node: node} do
    :ok = schema(node)
    parent = self()

    owner =
      spawn(fn ->
        {:ok, stream} = Node.stream(node, "SELECT 1", [], batch_rows: 1)
        send(parent, {:stream_open, self(), stream})
        Process.sleep(:infinity)
      end)

    assert_receive {:stream_open, ^owner, _stream}, 1_000
    assert Node.native_counters().cursors == 1
    Process.exit(owner, :kill)
    assert_eventually_no_cursor()
  end

  test "loads and additively reloads configured schema files" do
    dir = TestIsolation.tmp_dir!("schema-file")
    path = Path.join(dir, "schema.sql")
    File.write!(path, "CREATE TABLE file_items (id TEXT NOT NULL PRIMARY KEY, value TEXT);")

    config = %{config!("schema-reload") | schema_paths: [path]}
    assert {:ok, node} = Node.start_link(config)
    on_exit(fn -> Node.close(node) end)

    assert {:ok, %Result{columns: ["id", "value"]}} =
             Node.query(node, "SELECT * FROM file_items LIMIT 0")

    File.write!(
      path,
      "CREATE TABLE file_items (id TEXT NOT NULL PRIMARY KEY, value TEXT, revision INTEGER NOT NULL DEFAULT 0);"
    )

    assert :ok = Node.reload_schema(node)

    assert {:ok, %Result{columns: ["id", "value", "revision"]}} =
             Node.query(node, "SELECT * FROM file_items LIMIT 0")
  end

  test "applies additive schemas and rejects unsupported constraints", %{node: node} do
    :ok = schema(node)

    assert :ok =
             Node.apply_schema(
               node,
               "CREATE TABLE values_test (id TEXT NOT NULL PRIMARY KEY, int_value INTEGER, real_value REAL, text_value TEXT, blob_value BLOB, nullable TEXT, added INTEGER NOT NULL DEFAULT 0);"
             )

    assert {:ok, %Result{columns: columns}} =
             Node.query(node, "SELECT * FROM values_test LIMIT 0")

    assert "added" in columns

    assert {:error, %Error{category: :schema}} =
             Node.apply_schema(
               node,
               "CREATE TABLE unique_bad (id TEXT PRIMARY KEY, value TEXT UNIQUE);"
             )

    assert {:error, %Error{category: :schema}} =
             Node.apply_schema(
               node,
               "CREATE TABLE foreign_bad (id TEXT PRIMARY KEY, parent TEXT REFERENCES values_test(id));"
             )

    assert {:error, %Error{category: :schema}} =
             Node.apply_schema(
               node,
               "CREATE TABLE default_bad (id TEXT PRIMARY KEY, value TEXT NOT NULL);"
             )

    assert {:error, %Error{category: :schema}} =
             Node.apply_schema(node, "DROP TABLE values_test;")
  end

  defp schema(node) do
    Node.apply_schema(
      node,
      "CREATE TABLE values_test (id TEXT NOT NULL PRIMARY KEY, int_value INTEGER, real_value REAL, text_value TEXT, blob_value BLOB, nullable TEXT);"
    )
  end

  defp config!(name) do
    %Config{
      path: Path.join(TestIsolation.tmp_dir!(name), "node.db"),
      bind: "127.0.0.1:0",
      trusted_overlay: true,
      command_timeout: 5_000,
      max_statements: 100
    }
  end

  defp assert_eventually_no_cursor(attempts \\ 100)
  defp assert_eventually_no_cursor(0), do: assert(Node.native_counters().cursors == 0)

  defp assert_eventually_no_cursor(attempts) do
    if Node.native_counters().cursors == 0 do
      :ok
    else
      receive do
      after
        10 -> assert_eventually_no_cursor(attempts - 1)
      end
    end
  end
end
