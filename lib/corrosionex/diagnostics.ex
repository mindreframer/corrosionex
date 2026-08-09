defmodule Corrosionex.Diagnostics do
  @moduledoc """
  Bounded, redacted snapshot of one replica.

  Diagnostics contain identities, counts, queue levels, health, and lifecycle
  facts—not SQL, values, rows, credentials, or unbounded labels.
  """
  defstruct state: :stopped,
            actor_id: nil,
            cluster_id: nil,
            peer_address: nil,
            members: [],
            gaps: 0,
            queues: %{},
            resources: %{},
            heartbeat_ms: nil,
            fatal: nil

  @type t :: %__MODULE__{
          state: :starting | :ready | :closing | :stopped | :fatal | :unrecoverable,
          actor_id: String.t() | nil,
          cluster_id: non_neg_integer() | nil,
          peer_address: String.t() | nil,
          members: [map()],
          gaps: non_neg_integer(),
          queues: map(),
          resources: map(),
          heartbeat_ms: non_neg_integer() | nil,
          fatal: String.t() | nil
        }
end
