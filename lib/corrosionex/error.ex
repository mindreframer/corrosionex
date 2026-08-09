defmodule Corrosionex.Error do
  @moduledoc """
  Stable operation error returned by Corrosionex.

  Messages identify an operation and category but do not include SQL parameter
  values, rows, credentials, or private-key contents.
  """

  @enforce_keys [:category, :message]
  defexception [:category, :message, :operation, :retryable, details: %{}]

  @type category ::
          :invalid_config
          | :invalid_sql
          | :native
          | :not_ready
          | :closed
          | :busy
          | :timeout
          | :sqlite
          | :schema
          | :fatal
          | :unsupported

  @type t :: %__MODULE__{
          category: category(),
          message: String.t(),
          operation: atom() | nil,
          retryable: boolean() | nil,
          details: map()
        }

  @doc false
  def from_native(category, message) when is_atom(category) and is_binary(message) do
    {:error, %__MODULE__{category: category, message: message, retryable: false}}
  end
end
