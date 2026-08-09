defmodule Corrosionex.ReleaseContractTest do
  use ExUnit.Case, async: true

  alias Corrosionex.{Commit, Config, Error, Result}

  test "0.1 defaults and public result/error shapes are frozen" do
    config = %Config{path: "replica.db", bind: "127.0.0.1:0"}

    assert config.cache_size_kib == 65_536
    assert config.command_queue == 64

    assert {config.startup_timeout, config.command_timeout, config.shutdown_timeout} ==
             {15_000, 5_000, 10_000}

    assert {config.max_sql_bytes, config.max_parameters, config.max_statements} ==
             {1_048_576, 999, 100}

    assert {config.max_rows, config.max_result_bytes, config.stream_batch_rows} ==
             {10_000, 16_777_216, 256}

    assert %Result{columns: [], rows: [], row_count: 0, bytes: 0, elapsed_us: 0}
    assert %Commit{actor_id: "actor", version: nil, timestamp: nil, affected_rows: []}

    assert %Error{category: :busy, retryable: true} =
             elem(Error.from_native("busy", "queue is full"), 1)

    assert %Error{category: :native, retryable: false} =
             elem(Error.from_native("unknown_native_category", "bounded failure"), 1)
  end

  test "unsupported plaintext, platform, and delivery boundaries are documented" do
    readme = File.read!("README.md")
    install = File.read!("docs/installation.md")
    troubleshooting = File.read!("docs/troubleshooting.md")

    assert readme =~ "does not acknowledge receipt by another node"
    assert install =~ "x86_64-unknown-linux-gnu"
    assert install =~ "aarch64-unknown-linux-gnu"
    assert install =~ "aarch64-apple-darwin"
    assert install =~ "Windows, musl, Intel macOS"
    assert install =~ "CORROSIONEX_BUILD=1"
    assert troubleshooting =~ ":unrecoverable"
    assert troubleshooting =~ "Native crashes can terminate the whole VM"
  end
end
