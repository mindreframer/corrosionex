defmodule Corrosionex.SQL do
  @moduledoc false

  alias Corrosionex.{Config, Error, Value}

  @integer_min -9_223_372_036_854_775_808
  @integer_max 9_223_372_036_854_775_807

  def statement(sql, params, %Config{} = config) do
    with {:ok, sql} <- sql(sql, config.max_sql_bytes),
         {:ok, params} <- params(params, config.max_parameters) do
      {:ok, %{sql: sql, params: params}}
    end
  end

  def statements(statements, %Config{} = config) when is_list(statements) do
    cond do
      statements == [] ->
        error(:invalid_sql, "at least one statement is required")

      length(statements) > config.max_statements ->
        error(:invalid_sql, "statement count exceeds configured limit")

      true ->
        Enum.reduce_while(statements, {:ok, []}, fn
          {sql, params}, {:ok, output} ->
            collect_statement(sql, params, config, output)

          %{sql: sql, params: params}, {:ok, output} ->
            collect_statement(sql, params, config, output)

          _, _ ->
            {:halt, error(:invalid_sql, "invalid transaction statement shape")}
        end)
        |> case do
          {:ok, output} -> {:ok, Enum.reverse(output)}
          error -> error
        end
    end
  end

  def statements(_, _), do: error(:invalid_sql, "statements must be a list")

  def decode_rows(rows), do: Enum.map(rows, &Enum.map(&1, fn value -> decode_value(value) end))

  defp collect_statement(sql, params, config, output) do
    case statement(sql, params, config) do
      {:ok, statement} -> {:cont, {:ok, [statement | output]}}
      error -> {:halt, error}
    end
  end

  defp sql(sql, max_bytes) when is_binary(sql) do
    sql = String.trim(sql)

    sql =
      if String.ends_with?(sql, ";"),
        do: sql |> String.trim_trailing(";") |> String.trim(),
        else: sql

    cond do
      sql == "" -> error(:invalid_sql, "SQL statement is empty")
      byte_size(sql) > max_bytes -> error(:invalid_sql, "SQL exceeds configured byte limit")
      String.contains?(sql, ";") -> error(:invalid_sql, "exactly one SQL statement is required")
      true -> {:ok, sql}
    end
  end

  defp sql(_, _), do: error(:invalid_sql, "SQL must be UTF-8 text")

  defp params(params, max) when is_list(params) do
    if length(params) > max do
      error(:invalid_sql, "parameter count exceeds configured limit")
    else
      with {:ok, values} <- map_values(params) do
        {:ok, {:positional, values}}
      end
    end
  end

  defp params(params, max) when is_map(params) do
    if map_size(params) > max do
      error(:invalid_sql, "parameter count exceeds configured limit")
    else
      Enum.reduce_while(params, {:ok, []}, fn {key, value}, {:ok, output} ->
        with {:ok, key} <- parameter_name(key),
             {:ok, value} <- value(value) do
          {:cont, {:ok, [{key, value} | output]}}
        else
          error -> {:halt, error}
        end
      end)
      |> case do
        {:ok, values} -> {:ok, {:named, Enum.reverse(values)}}
        error -> error
      end
    end
  end

  defp params(_, _), do: error(:invalid_sql, "parameters must be a list or map")

  defp map_values(values) do
    Enum.reduce_while(values, {:ok, []}, fn value, {:ok, output} ->
      case value(value) do
        {:ok, value} -> {:cont, {:ok, [value | output]}}
        error -> {:halt, error}
      end
    end)
    |> case do
      {:ok, output} -> {:ok, Enum.reverse(output)}
      error -> error
    end
  end

  defp value(nil), do: {:ok, :null}

  defp value(value) when is_integer(value) and value in @integer_min..@integer_max,
    do: {:ok, {:integer, value}}

  defp value(value) when is_integer(value),
    do: error(:invalid_sql, "integer parameter is outside signed 64-bit range")

  defp value(value) when is_float(value) do
    if finite_float?(value),
      do: {:ok, {:real, value}},
      else: error(:invalid_sql, "real parameter must be finite")
  end

  defp value(%Value.Blob{data: data}) when is_binary(data),
    do: {:ok, {:blob, :binary.bin_to_list(data)}}

  defp value(value) when is_binary(value) do
    if String.valid?(value),
      do: {:ok, {:text, value}},
      else: error(:invalid_sql, "text parameter is not valid UTF-8; use Value.blob/1")
  end

  defp value(_), do: error(:invalid_sql, "unsupported SQLite parameter type")

  defp parameter_name(key) when is_atom(key), do: parameter_name(Atom.to_string(key))

  defp parameter_name(key) when is_binary(key) and byte_size(key) > 0 do
    if String.starts_with?(key, [":", "@", "$"]), do: {:ok, key}, else: {:ok, ":" <> key}
  end

  defp parameter_name(_),
    do: error(:invalid_sql, "named parameter keys must be non-empty strings or atoms")

  defp decode_value(:null), do: nil
  defp decode_value({:integer, value}), do: value
  defp decode_value({:real, value}), do: value
  defp decode_value({:text, value}), do: value
  defp decode_value({:blob, bytes}), do: Value.blob(:erlang.list_to_binary(bytes))

  defp finite_float?(value) do
    case :erlang.float_to_binary(value, [:compact]) do
      value when value in ["nan", "inf", "-inf"] -> false
      _ -> true
    end
  end

  defp error(category, message),
    do: {:error, %Error{category: category, message: message, retryable: false}}
end
