/// Shared timing constants for network, search and queue behavior.
const apiTimeout = Duration(seconds: 20);

/// Longest silence tolerated while a response body is being read, between
/// two chunks. A stall fails; a slow transfer that keeps sending does not.
const apiIdleTimeout = Duration(seconds: 20);

/// First-byte limit for export, backup, restore and upload requests. They
/// may take minutes before the server answers, so they wait up to this long.
const transferApiTimeout = Duration(minutes: 10);
const getRetryDelay = Duration(milliseconds: 450);
const searchDebounce = Duration(milliseconds: 350);
const watchFlushDelay = Duration(seconds: 5);
const discoverCacheTtl = Duration(minutes: 5);
const listCacheTtl = Duration(seconds: 60);
const exploreCacheTtl = Duration(minutes: 2);
const libraryCacheTtl = Duration(seconds: 60);
