# ADR 0003: pinned self-contained source

**Status:** accepted

The exact Corrosion revision is vendored with licenses, asset hashes, an upstream manifest, and a local patch ledger. A source copy rather than a sibling path or floating Git dependency makes clean Hex/source builds auditable and independent. Protocol modifications are prohibited; embedding seams are reviewable patches.
