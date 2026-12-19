# Limits

Every public input limit in asset_pipeline: each size, length, count, range and allowed set of values,
with the spec that proves it. Each limit is accepted at its edges, refused one step outside them, and
refused with the expected error (or the documented fallback). New limits add a row here in the same
pull request as their boundary spec.

## Components: caches, elements, CSS, reactive and safe values

Every public input limit in `src/components.cr` and `src/components/**`, with the spec that proves
each edge. Specs live under `spec/web/components/`. A row's "Outside edge → result" names the
exact error class and message pattern, or the documented fallback.

### Cache: memory store

| Area | Input | Accepted range | Outside edge → result | Source (file:line) | Spec (file + `describe`/`it` name) |
|---|---|---|---|---|---|
| cache/memory store | `MemoryCacheStore.new(maximum_bytes)`, one entry's charge (key + payload + 160) | charge ≤ `maximum_bytes` (stored at exactly the budget) | charge = budget + 1 → not stored, `exists?` false, `stored_bytes` 0 | src/components/cache/memory_cache_store.cr:244 | cache/bounded_memory_store_spec.cr `#maximum_bytes at its edges` › `at the upper edge` (both `it`s) |
| cache/memory store | `maximum_bytes` lower edge | 1 + 160 stores the smallest entry (1-byte key, empty value) | 0 → stores nothing (`stores nothing when the budget is zero`); -1 → treated as zero, stores nothing | src/components/cache/memory_cache_store.cr:228, :238, :244 | cache/bounded_memory_store_spec.cr `#maximum_bytes at its edges` › `at the lower edge`; existing `the byte budget` › `stores nothing when the budget is zero` |
| cache/memory store | `MemoryCacheStore.new` default budget | 32 MiB (33,554,432 bytes) | n/a (a default) | src/components/cache/memory_cache_store.cr:11 | cache/bounded_memory_store_spec.cr `defaults to a 32 MiB budget` |
| cache/memory store | cleared keys remembered for the stale-write guard (`FORGOTTEN_KEY_LIMIT`) | 4096 clears since a render began: an unrelated write from that render is stored | 4097 clears → the oldest record drops, the render can no longer be checked, `write_unless_cleared` returns false | src/components/cache/memory_cache_store.cr:20, :323 | cache/bounded_memory_store_spec.cr `FORGOTTEN_KEY_LIMIT` (3 `it`s) |
| cache/memory store | cleared key prefixes remembered (`FORGOTTEN_PREFIX_LIMIT`) | 256 prefix clears since a render began: an unrelated write is stored | 257 prefix clears → `write_unless_cleared` returns false | src/components/cache/memory_cache_store.cr:24, :334 | cache/bounded_memory_store_spec.cr `FORGOTTEN_PREFIX_LIMIT` (3 `it`s) |

### Cache: page cache and stored pages

| Area | Input | Accepted range | Outside edge → result | Source (file:line) | Spec (file + `describe`/`it` name) |
|---|---|---|---|---|---|
| cache/page cache | cleared pages remembered for a fragment build (`CLEARED_MARK_LIMIT`) | 8192 cleared pages: the oldest still builds with fragments | 8193 → the oldest mark drops (no fragment build), the newest is kept | src/components/cache/page_cache.cr:33, :219 | cache/page_cache_spec.cr `CLEARED_MARK_LIMIT` (3 `it`s) |
| cache/stored page | `StoredPage.from_bytes` payload length | ≥ `HEADER_BYTES` (30): a bare header with every field empty reads as a page | 29 bytes → nil | src/components/cache/stored_page.cr:82 | cache/page_cache_spec.cr `.from_bytes` › `at the lower edge` |
| cache/stored page | format marker byte | `0xA7` | `0xA6` → nil | src/components/cache/stored_page.cr:82 | cache/page_cache_spec.cr `.from_bytes` › `returns nil for a payload without the format marker` |
| cache/stored page | declared field sizes vs payload length | sum of the seven sizes = payload length | one byte more or less → nil | src/components/cache/stored_page.cr:85 | cache/page_cache_spec.cr `.from_bytes` › `at the declared field sizes` |
| cache/page answer | `Accept-Encoding` quality: `PageAnswer.refuses_coding?` | `q=0`, `q=0.`, `q=0.000` refuse the coding | `q=0.001`, `q=00`, `q=1` keep it | src/components/cache/page_answer.cr:98 | cache/page_answer_spec.cr `.refuses_coding?` (existing: `refuses a coding whose last parameter is a zero quality`, `keeps a coding whose last parameter is not a zero quality`) |
