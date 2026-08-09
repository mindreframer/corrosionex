defmodule Corrosionex.MixProject do
  use Mix.Project

  @version "0.1.0"
  @source_url "https://github.com/mindreframer/corrosionex"

  def project do
    [
      app: :corrosionex,
      version: @version,
      elixir: "~> 1.17",
      start_permanent: Mix.env() == :prod,
      deps: deps(),
      docs: [
        main: "readme",
        extras: [
          "README.md",
          "docs/installation.md",
          "docs/lifecycle.md",
          "docs/sql.md",
          "docs/clustering.md",
          "docs/operations.md",
          "docs/native-safety.md",
          "docs/provenance.md",
          "docs/troubleshooting.md",
          "docs/release.md",
          "SECURITY.md",
          "CHANGELOG.md"
        ]
      ],
      description: "Embedded eventually consistent SQLite replicas for Elixir",
      source_url: @source_url,
      package: package(),
      test_coverage: [summary: [threshold: 70]],
      test_ignore_filters: [&String.starts_with?(&1, "test/support/")]
    ]
  end

  def application do
    [
      mod: {Corrosionex.Application, []},
      extra_applications: [:logger]
    ]
  end

  defp deps do
    [
      {:rustler, "~> 0.36.2", runtime: false},
      {:rustler_precompiled, "~> 0.9"},
      {:telemetry, "~> 1.4"},
      {:exqlite, "~> 0.39", only: :test},
      {:ex_doc, "~> 0.40", only: :dev, runtime: false}
    ]
  end

  defp package do
    [
      licenses: ["Apache-2.0"],
      links: %{"Source" => @source_url},
      exclude_patterns: ["/target/"],
      files:
        ~w(lib native/corrosionex_native/src native/corrosionex_native/build.rs native/corrosionex_native/Cargo.toml
           native/corrosionex_native/Cargo.lock native/corrosionex_native/rust-toolchain.toml
           native/vendor/corrosion docs LICENSE NOTICE CHANGELOG.md SECURITY.md README.md
           mix.exs .formatter.exs) ++ Path.wildcard("checksum-*.exs")
    ]
  end
end
