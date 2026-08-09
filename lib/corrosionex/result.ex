defmodule Corrosionex.Result do
  @moduledoc "A bounded eager query result with typed rows."
  defstruct columns: [], rows: [], row_count: 0, bytes: 0, elapsed_us: 0

  @type t :: %__MODULE__{
          columns: [String.t()],
          rows: [[Corrosionex.Value.t()]],
          row_count: non_neg_integer(),
          bytes: non_neg_integer(),
          elapsed_us: non_neg_integer()
        }
end

defmodule Corrosionex.Batch do
  @moduledoc "One bounded pull-query batch."
  defstruct columns: [], rows: [], done?: false
  @type t :: %__MODULE__{columns: [String.t()], rows: [[Corrosionex.Value.t()]], done?: boolean()}
end
