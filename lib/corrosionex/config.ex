defmodule Corrosionex.Config do
  @moduledoc """
  Configuration for one embedded replica.

  Paths and bind addresses are exclusive within a BEAM. Plaintext peer traffic
  must be enabled explicitly with `trusted_overlay: true`; otherwise TLS is
  required. Sensitive key material is represented by paths and is redacted by
  inspection.
  """

  @enforce_keys [:path, :bind]
  defstruct path: nil,
            bind: nil,
            advertise: nil,
            bootstrap: [],
            schema_paths: [],
            cache_size_kib: 65_536,
            command_queue: 64,
            command_timeout: 5_000,
            shutdown_timeout: 10_000,
            max_sql_bytes: 1_048_576,
            max_parameters: 999,
            max_statements: 100,
            max_rows: 10_000,
            max_result_bytes: 16_777_216,
            stream_batch_rows: 256,
            trusted_overlay: false,
            tls: nil,
            member_id: nil,
            cluster_id: 0,
            max_mtu: nil,
            disable_gso: false,
            compression: false

  @type t :: %__MODULE__{
          path: Path.t(),
          bind: :inet.socket_address() | String.t(),
          advertise: :inet.socket_address() | String.t() | nil,
          bootstrap: [String.t()],
          schema_paths: [Path.t()],
          cache_size_kib: pos_integer(),
          command_queue: pos_integer(),
          command_timeout: pos_integer(),
          shutdown_timeout: pos_integer(),
          max_sql_bytes: pos_integer(),
          max_parameters: pos_integer(),
          max_statements: pos_integer(),
          max_rows: pos_integer(),
          max_result_bytes: pos_integer(),
          stream_batch_rows: pos_integer(),
          trusted_overlay: boolean(),
          tls: map() | nil,
          member_id: 0..65_535 | nil,
          cluster_id: 0..65_535,
          max_mtu: 1200..65_535 | nil,
          disable_gso: boolean(),
          compression: boolean()
        }

  defimpl Inspect do
    import Inspect.Algebra

    def inspect(config, opts) do
      safe = Map.from_struct(config) |> Map.update!(:tls, &redact/1)
      concat(["#Corrosionex.Config<", to_doc(safe, opts), ">"])
    end

    defp redact(nil), do: nil
    defp redact(_), do: "[REDACTED]"
  end
end
