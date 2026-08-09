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
end
