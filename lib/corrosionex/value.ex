defmodule Corrosionex.Value do
  @moduledoc """
  SQLite value contract.

  Values are `nil`, signed 64-bit integers, finite floats, UTF-8 strings, or an
  explicit `%Corrosionex.Value.Blob{}`. The wrapper prevents arbitrary bytes
  from being confused with SQLite text.
  """

  defmodule Blob do
    @moduledoc "An explicit SQLite BLOB value."
    @enforce_keys [:data]
    defstruct [:data]
    @type t :: %__MODULE__{data: binary()}
  end

  @type t :: nil | integer() | float() | String.t() | Blob.t()

  @spec blob(binary()) :: Blob.t()
  def blob(data) when is_binary(data), do: %Blob{data: data}
end
