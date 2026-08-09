defmodule Corrosionex.Native do
  @moduledoc false
  use Rustler,
    otp_app: :corrosionex,
    crate: :corrosionex_native,
    cargo: {:rustup, "1.89.0"},
    mode: if(Mix.env() == :prod, do: :release, else: :debug)

  def smoke, do: :erlang.nif_error(:nif_not_loaded)
  def translated_error, do: :erlang.nif_error(:nif_not_loaded)
  def contained_panic, do: :erlang.nif_error(:nif_not_loaded)
  def node_open(_config), do: :erlang.nif_error(:nif_not_loaded)
  def node_status(_resource, _timeout_ms), do: :erlang.nif_error(:nif_not_loaded)
  def node_close(_resource), do: :erlang.nif_error(:nif_not_loaded)

  def node_query(_resource, _statement, _timeout_ms, _max_rows, _max_bytes),
    do: :erlang.nif_error(:nif_not_loaded)

  def node_execute(_resource, _statements, _timeout_ms), do: :erlang.nif_error(:nif_not_loaded)
  def node_apply_schema(_resource, _statements), do: :erlang.nif_error(:nif_not_loaded)
  def node_backup(_resource, _path, _timeout_ms), do: :erlang.nif_error(:nif_not_loaded)
  def restore_database(_destination, _backup), do: :erlang.nif_error(:nif_not_loaded)
  def node_synchronize(_resource, _timeout_ms), do: :erlang.nif_error(:nif_not_loaded)

  def node_stream_open(_resource, _owner_pid, _statement, _timeout_ms, _batch_rows, _max_bytes),
    do: :erlang.nif_error(:nif_not_loaded)

  def stream_fetch(_cursor, _timeout_ms), do: :erlang.nif_error(:nif_not_loaded)
  def stream_close(_cursor), do: :erlang.nif_error(:nif_not_loaded)
  def native_counters, do: :erlang.nif_error(:nif_not_loaded)
end
