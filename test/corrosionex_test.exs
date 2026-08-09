defmodule CorrosionexTest do
  use ExUnit.Case, async: true

  alias Corrosionex.{Config, Error, TestIsolation}

  test "crosses the native boundary" do
    assert {:ok, %{backend: :embedded, nif: "0.1.0"}} = Corrosionex.native_smoke()
  end

  test "translates a normal native error" do
    assert {:error, %Error{category: :native, message: "deterministic native error"}} =
             Corrosionex.native_error()
  end

  test "contains a native panic without terminating the VM" do
    assert {:error, %Error{category: :contained_panic, message: "native panic contained"}} =
             Corrosionex.native_contained_panic()

    assert {:ok, _} = Corrosionex.native_smoke()
  end

  test "configuration inspection redacts transport security" do
    config = %Config{path: "/tmp/a.db", bind: "127.0.0.1:0", tls: %{key: "secret"}}
    inspected = inspect(config)
    assert inspected =~ "[REDACTED]"
    refute inspected =~ "secret"
  end

  test "isolated helpers allocate unique paths and dynamic endpoints" do
    first = TestIsolation.tmp_dir!("first")
    second = TestIsolation.tmp_dir!("second")
    refute first == second
    assert {{127, 0, 0, 1}, port} = TestIsolation.reserve_udp_endpoint!()
    assert port > 0
  end

  test "disposable child BEAM helper reaps a contained process" do
    assert {0, "child-ok\n"} = TestIsolation.child_beam!("IO.puts(\"child-ok\")")
  end
end
