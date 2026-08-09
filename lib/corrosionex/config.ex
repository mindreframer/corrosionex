defmodule Corrosionex.Config do
  @moduledoc """
  Configuration for one embedded replica.

  Paths and fixed bind addresses are exclusive within a BEAM. Plaintext peer
  traffic must be enabled explicitly with `trusted_overlay: true`; otherwise
  TLS certificate and key paths are required. Sensitive transport configuration
  is redacted by inspection and error translation.
  """

  @enforce_keys [:path, :bind]
  defstruct path: nil,
            bind: nil,
            advertise: nil,
            client_bind: nil,
            bootstrap: [],
            schema_paths: [],
            cache_size_kib: 65_536,
            command_queue: 64,
            startup_timeout: 15_000,
            command_timeout: 5_000,
            shutdown_timeout: 10_000,
            max_sql_bytes: 1_048_576,
            max_parameters: 999,
            max_statements: 100,
            max_rows: 10_000,
            max_result_bytes: 16_777_216,
            stream_batch_rows: 256,
            trusted_overlay: false,
            tls: nil,
            member_id: nil,
            cluster_id: 0,
            max_mtu: nil,
            idle_timeout_secs: 30,
            disable_gso: false,
            compression: false,
            compression_level: 3,
            fatal_policy: :report

  @type endpoint :: :inet.socket_address() | String.t()
  @type t :: %__MODULE__{
          path: Path.t(),
          bind: endpoint(),
          advertise: endpoint() | nil,
          client_bind: endpoint() | nil,
          bootstrap: [String.t()],
          schema_paths: [Path.t()],
          cache_size_kib: pos_integer(),
          command_queue: pos_integer(),
          startup_timeout: pos_integer(),
          command_timeout: pos_integer(),
          shutdown_timeout: pos_integer(),
          max_sql_bytes: pos_integer(),
          max_parameters: pos_integer(),
          max_statements: pos_integer(),
          max_rows: pos_integer(),
          max_result_bytes: pos_integer(),
          stream_batch_rows: pos_integer(),
          trusted_overlay: boolean(),
          tls: map() | nil,
          member_id: 0..65_535 | nil,
          cluster_id: 0..65_535,
          max_mtu: 1200..65_535 | nil,
          idle_timeout_secs: pos_integer(),
          disable_gso: boolean(),
          compression: boolean(),
          compression_level: 1..22,
          fatal_policy: :report | {module(), atom(), list()}
        }

  @doc false
  @spec to_native(t()) :: {:ok, map()} | {:error, Corrosionex.Error.t()}
  def to_native(%__MODULE__{} = config) do
    with :ok <- validate_positive(config),
         {:ok, bind} <- endpoint(config.bind, :bind),
         {:ok, advertise} <- optional_endpoint(config.advertise, :advertise),
         {:ok, client_bind} <- optional_endpoint(config.client_bind, :client_bind),
         :ok <- validate_security(config),
         :ok <- validate_transport(config),
         {:ok, tls} <- normalize_tls(config.tls) do
      {:ok,
       %{
         path: Path.expand(config.path),
         bind: bind,
         advertise: advertise,
         client_bind: client_bind,
         bootstrap: config.bootstrap,
         schema_paths: Enum.map(config.schema_paths, &Path.expand/1),
         cache_size_kib: config.cache_size_kib,
         command_queue: config.command_queue,
         startup_timeout_ms: config.startup_timeout,
         shutdown_timeout_ms: config.shutdown_timeout,
         trusted_overlay: config.trusted_overlay,
         member_id: config.member_id,
         cluster_id: config.cluster_id,
         max_mtu: config.max_mtu,
         idle_timeout_secs: config.idle_timeout_secs,
         disable_gso: config.disable_gso,
         compression: config.compression,
         compression_level: config.compression_level,
         tls_cert_file: tls.cert_file,
         tls_key_file: tls.key_file,
         tls_ca_file: tls.ca_file,
         tls_insecure: tls.insecure,
         tls_client_cert_file: tls.client_cert_file,
         tls_client_key_file: tls.client_key_file
       }}
    end
  end

  defp validate_positive(config) do
    fields = [
      :cache_size_kib,
      :command_queue,
      :startup_timeout,
      :command_timeout,
      :shutdown_timeout,
      :max_sql_bytes,
      :max_parameters,
      :max_statements,
      :max_rows,
      :max_result_bytes,
      :stream_batch_rows
    ]

    case Enum.find(
           fields,
           &(not (is_integer(Map.fetch!(config, &1)) and Map.fetch!(config, &1) > 0))
         ) do
      nil ->
        if config.command_queue <= 65_536 do
          :ok
        else
          invalid("command_queue must be within 1..=65536")
        end

      field ->
        invalid("#{field} must be a positive integer")
    end
  end

  defp validate_security(%{trusted_overlay: false, tls: nil}),
    do: invalid("TLS is required unless trusted_overlay is explicitly enabled")

  defp validate_security(%{trusted_overlay: trusted, tls: tls})
       when is_boolean(trusted) and (is_map(tls) or is_nil(tls)),
       do: :ok

  defp validate_security(_), do: invalid("invalid trusted_overlay or TLS configuration")

  defp validate_transport(config) do
    cond do
      not is_list(config.bootstrap) or not Enum.all?(config.bootstrap, &is_binary/1) ->
        invalid("bootstrap must be a list of addresses or DNS names")

      config.max_mtu != nil and
          (not is_integer(config.max_mtu) or config.max_mtu < 1200 or config.max_mtu > 65_535) ->
        invalid("max_mtu must be within 1200..=65535")

      config.member_id != nil and config.member_id not in 0..65_535 ->
        invalid("member_id must be within 0..=65535")

      config.cluster_id not in 0..65_535 ->
        invalid("cluster_id must be within 0..=65535")

      not is_integer(config.idle_timeout_secs) or config.idle_timeout_secs <= 0 ->
        invalid("idle_timeout_secs must be a positive integer")

      config.compression_level not in 1..22 ->
        invalid("compression_level must be within 1..=22")

      not valid_fatal_policy?(config.fatal_policy) ->
        invalid("fatal_policy must be :report or {module, function, args}")

      true ->
        :ok
    end
  end

  defp valid_fatal_policy?(:report), do: true

  defp valid_fatal_policy?({module, function, args}),
    do: is_atom(module) and is_atom(function) and is_list(args)

  defp valid_fatal_policy?(_), do: false

  defp normalize_tls(nil) do
    {:ok,
     %{
       cert_file: nil,
       key_file: nil,
       ca_file: nil,
       insecure: false,
       client_cert_file: nil,
       client_key_file: nil
     }}
  end

  defp normalize_tls(tls) when is_map(tls) do
    cert = map_get(tls, :cert_file)
    key = map_get(tls, :key_file)
    client_cert = map_get(tls, :client_cert_file)
    client_key = map_get(tls, :client_key_file)

    cond do
      not (is_binary(cert) and is_binary(key)) ->
        invalid_result("TLS cert_file and key_file are required")

      (is_nil(client_cert) and not is_nil(client_key)) or
          (not is_nil(client_cert) and is_nil(client_key)) ->
        invalid_result("mTLS client certificate and key must be configured together")

      true ->
        {:ok,
         %{
           cert_file: Path.expand(cert),
           key_file: Path.expand(key),
           ca_file: expand_optional(map_get(tls, :ca_file)),
           insecure: map_get(tls, :insecure, false) == true,
           client_cert_file: expand_optional(client_cert),
           client_key_file: expand_optional(client_key)
         }}
    end
  end

  defp endpoint({ip, port}, _field)
       when is_tuple(ip) and is_integer(port) and port in 0..65_535 do
    case :inet.ntoa(ip) do
      {:error, _} -> invalid_result("invalid IP endpoint")
      chars -> {:ok, "#{chars}:#{port}"}
    end
  end

  defp endpoint(value, _field) when is_binary(value) do
    case URI.parse("scheme://#{value}") do
      %URI{host: host, port: port}
      when is_binary(host) and is_integer(port) and port in 0..65_535 ->
        {:ok, value}

      _ ->
        invalid_result("invalid socket endpoint")
    end
  end

  defp endpoint(_, field), do: invalid_result("invalid #{field} endpoint")
  defp optional_endpoint(nil, _field), do: {:ok, nil}
  defp optional_endpoint(value, field), do: endpoint(value, field)

  defp map_get(map, key, default \\ nil),
    do: Map.get(map, key, Map.get(map, to_string(key), default))

  defp expand_optional(nil), do: nil
  defp expand_optional(path) when is_binary(path), do: Path.expand(path)
  defp expand_optional(_), do: nil

  defp invalid(message), do: {:error, Corrosionex.Error.invalid_config(message)}
  defp invalid_result(message), do: invalid(message)

  defimpl Inspect do
    import Inspect.Algebra

    def inspect(config, opts) do
      safe = Map.from_struct(config) |> Map.update!(:tls, &redact/1)
      concat(["#Corrosionex.Config<", to_doc(safe, opts), ">"])
    end

    defp redact(nil), do: nil
    defp redact(_), do: "[REDACTED]"
  end
end
