defmodule Corrosionex.Commit do
  @moduledoc """
  Descriptor for a successful local commit.

  `version` can be `nil` for a no-op. This is never a quorum or remote receipt.
  """
  @enforce_keys [:actor_id]
  defstruct [:actor_id, :version, :timestamp, affected_rows: []]

  @type t :: %__MODULE__{
          actor_id: String.t(),
          version: non_neg_integer() | nil,
          timestamp: String.t() | nil,
          affected_rows: [non_neg_integer()]
        }
end
