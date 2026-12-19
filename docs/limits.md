# Limits

Every public input limit in asset_pipeline: each size, length, count, range and allowed set of values,
with the spec that proves it. Each limit is accepted at its edges, refused one step outside them, and
refused with the expected error (or the documented fallback). New limits add a row here in the same
pull request as their boundary spec.

## Components: caches, elements, CSS, reactive and safe values

Every public input limit in `src/components.cr` and `src/components/**`, with the spec that proves
each edge. Specs live under `spec/web/components/`. Each table uses the pull request template's
Boundaries columns: the input, its valid range, the source of the limit (code `file:line`, plus the
standard and section where one governs it), the smallest and largest valid values, each value one step
outside with the exact error class and message pattern asserted (or the documented fallback), and the
`path:line` of every `it` that proves an edge. "Unbounded" in Largest means the code sets no upper edge;
the outside cell says why.

### Cache: memory store

| Input | Valid range | Source of the limit (code file:line, plus the standard and section where one applies) | Smallest valid | Largest valid | One step outside each, and the exact error asserted | Spec (path:line of each `it` that proves an edge) |
|---|---|---|---|---|---|---|
| `MemoryCacheStore.new(maximum_bytes : Int64)`: one entry's charge (key bytes + value bytes + 160) | charge ≤ `maximum_bytes`; an empty key is accepted | src/components/cache/memory_cache_store.cr:244 | 160: an empty key and empty value in a budget of 160 | charge = budget: a 1-byte key and 10-byte value (171) in a budget of 171 | budget 159 with the 160-byte entry → not stored, `exists?` false, `stored_bytes` 0; charge = budget + 1 → not stored, `stored_bytes` 0; budget -1 → treated as 0, stores nothing | spec/web/components/cache/bounded_memory_store_spec.cr:225, spec/web/components/cache/bounded_memory_store_spec.cr:218, spec/web/components/cache/bounded_memory_store_spec.cr:232, spec/web/components/cache/bounded_memory_store_spec.cr:247, spec/web/components/cache/bounded_memory_store_spec.cr:240, spec/web/components/cache/bounded_memory_store_spec.cr:254, spec/web/components/cache/bounded_memory_store_spec.cr:60 |
| `MemoryCacheStore.new` default budget | a default of 33,554,432 bytes (32 MiB) | src/components/cache/memory_cache_store.cr:11 | 33,554,432 (the default) | 33,554,432 (the default) | none: a default, not a limit | spec/web/components/cache/bounded_memory_store_spec.cr:11 |
| cleared keys remembered for the stale-write guard (`FORGOTTEN_KEY_LIMIT`) | 0 to 4096 clears since a render began: an unrelated write from that render is stored | src/components/cache/memory_cache_store.cr:20 | 0 clears | 4096 clears | 4097 clears → the oldest record drops, the render can no longer be checked, `write_unless_cleared` returns false | spec/web/components/cache/bounded_memory_store_spec.cr:271, spec/web/components/cache/bounded_memory_store_spec.cr:279, spec/web/components/cache/bounded_memory_store_spec.cr:288 |
| cleared key prefixes remembered (`FORGOTTEN_PREFIX_LIMIT`) | 0 to 256 prefix clears since a render began: an unrelated write is stored | src/components/cache/memory_cache_store.cr:24 | 0 prefix clears | 256 prefix clears | 257 prefix clears → `write_unless_cleared` returns false | spec/web/components/cache/bounded_memory_store_spec.cr:304, spec/web/components/cache/bounded_memory_store_spec.cr:312, spec/web/components/cache/bounded_memory_store_spec.cr:321 |

### Cache: page cache and stored pages

| Input | Valid range | Source of the limit (code file:line, plus the standard and section where one applies) | Smallest valid | Largest valid | One step outside each, and the exact error asserted | Spec (path:line of each `it` that proves an edge) |
|---|---|---|---|---|---|---|
| cleared pages remembered for a fragment build (`CLEARED_MARK_LIMIT`) | 0 to 8192 cleared pages remembered: with none, a build stores no fragments; with 1 to 8192, the oldest cleared page still builds with fragments | src/components/cache/page_cache.cr:33 | 0 cleared pages (no fragments stored); 1 cleared page (builds with fragments) | 8192 cleared pages | 8193 → the oldest mark drops (no fragment build), the newest is kept | spec/web/components/cache/page_cache_spec.cr:265, spec/web/components/cache/page_cache_spec.cr:276, spec/web/components/cache/page_cache_spec.cr:499, spec/web/components/cache/page_cache_spec.cr:506 |
| `StoredPage.from_bytes(encoded : Bytes)` payload length (all bytes, header included) | ≥ `HEADER_BYTES` (30) | src/components/cache/stored_page.cr:82 | 30 bytes: a bare header with every field empty reads as a page | unbounded: any `Bytes` whose declared field sizes match it | 29 bytes → nil; 0 bytes (empty) → nil | spec/web/components/cache/page_cache_spec.cr:531, spec/web/components/cache/page_cache_spec.cr:539, spec/web/components/cache/page_cache_spec.cr:545 |
| `StoredPage.from_bytes` format marker byte | exactly `0xA7` | src/components/cache/stored_page.cr:82 | `0xA7` | `0xA7` | `0xA6` → nil; `0xA8` → nil | spec/web/components/cache/page_cache_spec.cr:531, spec/web/components/cache/page_cache_spec.cr:551, spec/web/components/cache/page_cache_spec.cr:555 |
| `StoredPage.from_bytes` declared field sizes (seven little-endian `UInt32`s) | `HEADER_BYTES` + sum of the seven sizes = payload length | src/components/cache/stored_page.cr:85 | every size 0 in a 30-byte payload | sizes summing to the payload after the header (5 in a 35-byte payload) | sum one byte more or one byte less than the payload → nil | spec/web/components/cache/page_cache_spec.cr:531, spec/web/components/cache/page_cache_spec.cr:561, spec/web/components/cache/page_cache_spec.cr:569 |
| `PageAnswer.refuses_coding?` `Accept-Encoding` quality | a last parameter of `q=0`, `q=0.`, `q=0.000` refuses the coding | src/components/cache/page_answer.cr:98; RFC 9110 §12.4.2 (quality values) | `q=0` | `q=0.000` | `q=0.001`, `q=00`, `q=1` → the coding is kept | spec/web/components/cache/page_answer_spec.cr:41, spec/web/components/cache/page_answer_spec.cr:47 |
