# Engineering Notes: Oracle Guest Checks Refresh (Legacy Mode)

This document summarizes the decisions and implementation details that restored fast refresh performance, aligning the new app with the legacy behavior.

## Goals

- Optimize Oracle BIAPI getGuestChecks throughput for configurations with many locations.
- Avoid blocking behavior from slow/failed calls; keep progress moving.
- Keep UI responsive without coupling perceived speed to Supabase writes.
- Maintain “single-write-at-the-end” persistence (for now).

## Final Architecture (Legacy/Oracle Mode)

- Concurrency
  - Launch one Task per location (no client-side batching).
  - Use a dedicated `URLSession` (ephemeral):
    - `httpMaximumConnectionsPerHost = 32`
    - `timeoutIntervalForRequest = 25s`
    - `timeoutIntervalForResource = 120s`
    - `waitsForConnectivity = true`

- Retry
  - `maxRetries = 3` with exponential backoff: 0.5s, 1.0s, 2.0s.
  - Retries for transient network errors (NSURLErrorTimedOut, NetworkConnectionLost, DNS, etc.) and HTTP 5xx.

- Preload
  - Only preload `curUTC` for all locations (single pass, chunked).
  - Do not preload `guest_checks` (removes heavy upfront queries).

- Blacklist
  - Static, read from `biapi_configurations.loc_ref_blacklist` (array of strings).
  - Case-insensitive `contains` against both `locRef` and `name`.
  - Applied before any Oracle calls; excluded locations are not requested.
  - DEBUG logs list matched patterns and excluded locations (first 20).

- Error Tolerance
  - Use `withTaskGroup` (not throwing). A failure on one location never cancels the others.
  - Progress increases on both success and failure to keep the bar consistent.

- Persistence (current policy)
  - Collect all Oracle results in memory.
  - After the API phase completes:
    - Read existing cache only for locations that changed.
    - Merge (append new unique `guestCheckId`) and upsert in chunks of 100 into `daily_sales_cache_getguestchecks`.
    - Save a single aggregate row into `daily_sales_cache_bylocref`.
  - No device-local persistent cache. UI always reloads from Supabase at the end.

## Files & Key Methods

- `MyApp01/Services/RefreshService.swift`
  - `refresh(date:userId:configurationId:progress:)`
    - Preloads `curUTC` → launches one Task per location (no batches) → retries → aggregates in memory → persists at the end.
  - `fetchLocationRefs(...)`
    - Applies blacklist from Supabase. DEBUG logs for excluded locations and patterns.
  - `fetchGuestChecksWithRetry(...)`
    - Implements retry/backoff for transient errors and 5xx.
  - Dedicated `urlSession` tuned for high throughput.

- `MyApp01/Views/HomeView.swift`
  - Shows “Preparazione…” during preload and a progress bar while locations complete.
  - Uses transient in-memory `liveByLoc` for immediate KPIs; cleans up after refresh and reloads from Supabase.

## Rationale (What We Learned)

1) Throughput comes from wide concurrency and short timeouts with retry—not from batching.
2) Preloading only the minimum (curUTC) avoids heavy upfront cost.
3) Failures must not cancel siblings; non-throwing TaskGroup is critical.
4) Writes to Supabase can be decoupled from UI; “single write at the end” is fine as long as reads are fast.

## Future Options

- Optional per-location immediate writes (like legacy) for even more overlap, if needed.
- Dynamic tuning: reduce/increase `httpMaximumConnectionsPerHost` based on observed failure rate.
- DB indexes for preloads and aggregates (see advisory notes) if needed for very large datasets.

