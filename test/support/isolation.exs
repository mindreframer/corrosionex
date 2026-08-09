defmodule Corrosionex.TestIsolation do
  @moduledoc false

  def tmp_dir!(name \\ "case") do
    root = Path.join(System.tmp_dir!(), "corrosionex-tests")
    File.mkdir_p!(root)
    path = Path.join(root, "#{name}-#{System.unique_integer([:positive, :monotonic])}")
    File.mkdir_p!(path)
    ExUnit.Callbacks.on_exit(fn -> File.rm_rf!(path) end)
    path
  end

  def reserve_udp_endpoint! do
    {:ok, socket} = :gen_udp.open(0, [:binary, ip: {127, 0, 0, 1}, active: false])
    {:ok, port} = :inet.port(socket)
    :ok = :gen_udp.close(socket)
    {{127, 0, 0, 1}, port}
  end

  def child_beam!(expression, timeout \\ 10_000) do
    executable = System.find_executable("elixir") || raise "elixir executable not found"

    port =
      Port.open({:spawn_executable, executable}, [
        :binary,
        :exit_status,
        :stderr_to_stdout,
        args: ["-e", expression]
      ])

    collect_port(port, System.monotonic_time(:millisecond) + timeout, [])
  end

  defp collect_port(port, deadline, output) do
    remaining = max(deadline - System.monotonic_time(:millisecond), 0)

    receive do
      {^port, {:data, data}} -> collect_port(port, deadline, [output, data])
      {^port, {:exit_status, status}} -> {status, IO.iodata_to_binary(output)}
    after
      remaining ->
        Port.close(port)
        raise "child BEAM timed out"
    end
  end
end
