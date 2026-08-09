defmodule Corrosionex.Node do
  @moduledoc """
  OTP owner for one embedded Corrosion replica.

  The lifecycle implementation is introduced only after the embedded Rust core
  exists. ROADMAP001 does not define a Port or executable fallback.
  """

  @typedoc "A GenServer name accepted by OTP."
  @type name :: GenServer.name()
end
