# Installation and compatibility

Add `{:corrosionex, "~> 0.1.0"}` to `deps/0`. Corrosionex 0.1.x supports Elixir 1.17 or later, OTP's NIF 2.15 ABI, and these precompiled targets:

| Target | CR-SQLite asset | Delivery |
|---|---|---|
| `x86_64-unknown-linux-gnu` | Linux x86-64 | precompiled or source |
| `aarch64-unknown-linux-gnu` | Linux ARM64 | precompiled or source |
| `aarch64-apple-darwin` | Apple Silicon | precompiled or source |

Windows, musl, Intel macOS, and other targets are unsupported in 0.1.0. They do not receive a nearby or universal binary. If a release checksum is present, RustlerPrecompiled selects only an exact target/NIF match and verifies the download. Set `CORROSIONEX_BUILD=1` to force a package-owned source build. A source build requires Rust 1.89.0, a C compiler, and normal platform build tools; it uses the vendored Corrosion source and target-correct CR-SQLite artifact.

Corrosionex's OTP application starts no replicas. Add each replica to your own supervisor:

```elixir
config = %Corrosionex.Config{
  path: Path.join(System.tmp_dir!(), "my-replica.db"),
  bind: "127.0.0.1:0",
  trusted_overlay: true
}

children = [{Corrosionex.Node, config}]
{:ok, supervisor} = Supervisor.start_link(children, strategy: :one_for_one)
Supervisor.stop(supervisor)
```

Production deployments should use durable unique paths, fixed routable peer endpoints, and TLS unless an authenticated encrypted overlay already protects packets. Include the downloaded NIF under the dependency's `priv/native` in a normal `mix release`; no Corrosion executable or runtime Rust installation is needed for a precompiled target.

## Compatibility policy

The public 0.1.x surface is `Corrosionex`, `Corrosionex.Node`, `Config`, `Value`, `Result`, `Batch`, `Commit`, `Error`, and `Diagnostics`. Patch releases may add optional fields or error detail but do not rename functions, change defaults, or weaken documented bounds. Any future incompatible API, persistence, wire, CR-SQLite, or identity change requires a minor release while the project is below 1.0 and explicit changelog/reseed guidance. Deprecations are documented for at least one minor release where safe; native safety or security removals may be immediate and will be called out.

Corrosion wire/persistence compatibility is pinned to the revision in [provenance](provenance.md). Do not assume compatibility with arbitrary Corrosion executables or databases from another revision.
