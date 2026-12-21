# Discover loading review · 21 December 2026

Scrobr 1.13.7 started eight Movies and nine Shows calls on entry. The initial
Movies page waited for all eight, including streaming and trailers. A slow
service could hide already available posters. Shows also requested movie
trailers it never displayed. The screen held back even cached rows when one
cache entry was missing.

## Changes and evidence

- Opening Movies now starts eight Scrob reads instead of seventeen. Shows
  starts its eight on demand. These are app calls before cache hits, retries
  or artwork requests. The optional TVmaze row has a separate cache and
  schedule requests. Switching to Shows for the first time can take longer
  than a fully preloaded tab.
- Each response updates its own row in display order. A pending streaming
  request no longer blocks Trending. The widget test holds streaming open,
  checks for visible results, switches tabs and disposes during loading.
  Pull to refresh bypasses the five-minute cache and retains usable rows.
- See all previously fetched page one again with an explicit page parameter.
  Trending and Top Rated now share the Discover cache key and lifetime.
  A regression test checks both the key and the refresh override. Single-page
  shelves no longer append a duplicate page when scrolled to the end.

## How to measure on a device

Use the same account, network and server for both builds. Compare cold and
warm starts separately. Time from selecting Discover to the first usable
title, then to the first poster image, first Shows title and See all grid.
Repeat five times per build and compare medians. Check scrolling while late
rows arrive. Explore already loads one results page at a time with a two-minute
cache. These changes do not reduce the server's own processing time.

The counts above come from call sites and controlled test inputs. No device
latency or production server benchmark was available for this review.
