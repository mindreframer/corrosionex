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
          | :already_open
          | :not_ready
          | :closed
          | :busy
          | :timeout
          | :sqlite
          | :schema
          | :backup
          | :restore
          | :fatal
          | :unrecoverable
          | :unsupported

  @type t :: %__MODULE__{
          category: category(),
          message: String.t(),
          operation: atom() | nil,
          retryable: boolean() | nil,
          details: map()
        }

  @doc false
  def invalid_config(message) do
    %__MODULE__{category: :invalid_config, message: message, retryable: false}
  end

  @doc false
  def from_native(category, message) when is_atom(category) and is_binary(message) do
    {:error, %__MODULE__{category: category, message: message, retryable: false}}
  end

  def from_native(category, message) when is_binary(category) and is_binary(message) do
    known =
      ~w(invalid_config native already_open not_ready closed busy timeout sqlite schema backup restore fatal unrecoverable unsupported)a

    atom = String.to_existing_atom(category)
    category = if atom in known, do: atom, else: :native

    {:error,
     %__MODULE__{category: category, message: message, retryable: category in [:busy, :timeout]}}
  rescue
    ArgumentError ->
      {:error, %__MODULE__{category: :native, message: message, retryable: false}}
  end
end
