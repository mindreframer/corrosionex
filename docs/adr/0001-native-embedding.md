# ADR 0001: native embedding

**Status:** accepted

Corrosionex embeds Corrosion through Rustler. One dedicated owner thread and its Tokio runtime own each agent. A bounded NIF seam replaces Corrosion's executable and client-facing servers. This keeps real QUIC/SWIM/CR-SQLite behavior while avoiding a separately operated process. The tradeoff is that unsafe native failure can affect the BEAM; bounded shutdown failures are therefore reported honestly as unrecoverable.
