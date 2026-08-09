defmodule Corrosionex.FatalPolicy do
  @moduledoc """
  Application-controlled hook for unrecoverable native state.

  The default `:report` policy leaves the decision to the caller. A configured
  `{module, function, extra_args}` callback receives the `Corrosionex.Error` as
  its first argument. The library never calls `System.stop/1` itself; an
  application whose BEAM is disposable may choose that action in its callback.
  """

  def invoke(:report, _error), do: :ok

  def invoke({module, function, arguments}, error)
      when is_atom(module) and is_atom(function) and is_list(arguments) do
    apply(module, function, [error | arguments])
  rescue
    exception -> {:error, exception}
  catch
    kind, reason -> {:error, {kind, reason}}
  end

  def invoke(_, _error), do: {:error, :invalid_fatal_policy}
end
