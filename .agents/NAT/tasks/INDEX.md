# clogs-bridge Development Tasks

## Task Index

| Task | Title | Status | Priority | Created At |
| --- | --- | --- | --- | --- |
| [001](001-package-foundation-shared-config.md) | Package Foundation & Shared Config | Done | High |  |
| [002](002-client-log-capture-forwarding.md) | Client Log Capture & Forwarding | Done | High |  |
| [003](003-server-log-receiving-runtime-control.md) | Server Log Receiving & Runtime Control | Done | High |  |
| [004](004-file-storage-session-management.md) | File Storage & Session Management | Done | Medium |  |
| [005](005-client-side-tests-end-to-end-hardening.md) | Client-Side Tests & End-to-End Hardening | Done | Medium |  |
| [006](006-client-log-buffering-stacking.md) | Client Log Buffering & Stacking | Done | Medium |  |
| [007](007-server-rate-limiting.md) | Server-Side Rate Limiting | Done | Medium |  |
| [008](008-fix-client-log-capture-subscription.md) | Fix Client Log Capture Subscription | Done | High |  |
| [009](009-server-client-settings-sync.md) | Server → Client Settings Sync | Done | Medium |  |
| [010](010-regression-tests-storage-reentrancy.md) | Regression Tests for Storage Guarded-Open and Re-entrancy Guard | Done | Medium |  |
| [011](011-rate-limit-report-dev-mode.md) | Dev Mode That Reports Rate-Limit Drops in the Console | Done | Medium |  |
| [012](012-improve-test-maintainability.md) | Improve Test Maintainability & Settings Lifecycle | Done | Medium |  |
| [013](013-adapt-tests-without-collider-isolation.md) | Adapt Logging Fixtures to Shared State | Done | High | 2026-10-14T20:30:39+00:00 |
| [014](014-expose-rate-limit-reset-provenance.md) | Expose Rate Limit Reset Provenance | Implemented | Medium | 2026-10-16T19:25:14+00:00 |

## Development Order

### Phase 1: Foundation
1. 001 - Package Foundation & Shared Config

### Phase 2: Features
2. 002 - Client Log Capture & Forwarding
3. 003 - Server Log Receiving & Runtime Control
4. 004 - File Storage & Session Management

### Phase 3: Bug Fix (blocks feature usability)
5. 008 - Fix Client Log Capture Subscription (fixes 002 — capture currently never fires)

### Phase 4: Enhancements
6. 006 - Client Log Buffering & Stacking
7. 007 - Server-Side Rate Limiting

### Phase 5: Quality
8. 005 - Client-Side Tests & End-to-End Hardening

### Phase 6: Follow-ups (from session report 2026-08-15)
9. 009 - Server → Client Settings Sync
10. 010 - Regression Tests for Storage Guarded-Open and Re-entrancy Guard

### Phase 7: Observability (from session report 2026-08-15)
11. 011 - Dev Mode That Reports Rate-Limit Drops in the Console (depends on 007 — build on the rate-limit state)

### Phase 8: Maintainability
12. 012 - Improve Test Maintainability & Settings Lifecycle

## Dependencies

```
001 (Foundation)
├── 002 (Client Capture & Forwarding)
│       └── 008 (Fix Client Log Capture Subscription)   [fixes 002]
├── 003 (Server Receiving & Runtime Control)
└── 004 (File Storage & Session Management)
        │
        ├── 006 (Client Log Buffering & Stacking)   [depends on 002, 003, 004]
        ├── 007 (Server-Side Rate Limiting)         [depends on 003]
        └── 005 (Client-Side Tests & End-to-End Hardening)  [depends on 002, 003, 004, 006, 007]

009 (Server → Client Settings Sync)   [depends on 001 (shared config), 002, 003]

010 (Regression Tests: Storage Guarded-Open & Re-entrancy Guard)  [depends on 005, 006, 007]

011 (Rate-Limit Report Dev Mode)  [depends on 007 — reads RateLimitEnabled/MaxLogsPerSecond state; adds RateLimitReport setting]

012 (Improve Test Maintainability) [depends on 001, 005, 007, 009, 011]
```

## Estimated Effort

| Task | Estimated Hours |
|------|-----------------|
| 001 | 2-4 |
| 002 | 3-5 |
| 003 | 4-6 |
| 004 | 3-5 |
| 008 | 1-2 |
| 006 | 3-5 |
| 007 | 2-4 |
| 005 | 3-5 |
| 009 | 2-4 |
| 010 | 2-3 |
| 011 | 2-3 |
| 012 | 1-2 |
| **Total** | **26-45** |
