# Composition audit of rain-core

Baseline: rain-core `97c6d3ee76c83b50ecf9795d7aad5d1b15acc30f` on mihomo
`0455d0d28c4526937380505153e65a843d8612e8` (`v1.19.34`). The audited series had
148 patches, including `xray/0115` for caller-buffer ownership in pinned smux
and `0116` for enrollment control-body bounds; the series that followed had 152
and is archived at tag `series-152`.
Patch ids below name the historical series that was current when each pass ran;
`consolidation.json` maps every historical patch to the 37-patch component
series that replaced it, and the consolidated trees are byte-identical. The
active series adds `core/0113` (OpenVPN datagram buffers), `core/0170`
(adaptive relay buffers), `core/0180` (MMDB reader lifetime), `core/0190`
(FakeIP pool state), `core/0191` (engine lifecycle), `core/0192`
(low-memory QUIC windows), `core/0193` (GEO list lifetime) and `core/0072` (XHTTP packet-up
write slots and response window), so it has 45 patches at the tested revision; those components are outside the
historical consolidation. `core/0073` moved from the RainClash layer because it is generic XHTTP
engine work; it is covered by the same composition checks.
The broad matrix below tested 139 patches; focused `0116` acceptance is
recorded separately below. An independent pass against `fce67462` reported
RC-019..RC-028, and a later pass against the then-current `main` (still
documented as `97c6d3e`) reported RC-029..RC-038; both sets are triaged and
closed below. RC-001..RC-038 are fixed or answered with evidence.
Evidence is bounded regression/build evidence, not an exhaustive audit of every
donor patch, peer, or platform. No commit, push, deploy, or production rollout
was made.

## Findings

| ID | Carried fix | Regression evidence |
|---|---|---|
| RC-001..005 | `xray/0074` | `TestTCPHandshakeWaitClose`, `TestTCPReadBeforeWriteDeadline`, `TestConcurrentHandshakeAndClose`: symmetric server wait and `CloseWrite`. `TestUDPStandaloneConcurrentHandshake`: 32 writers share one destination handshake. `TestUDPReadBufferBounds`: prefix/standalone reads copy exactly, including zero length. `TestUDPPeerStateIsolation`: no last-peer fallback under `-race`. `TestUDPStandaloneDeadlinesAndClose`: deadline changes release waiters and a full receive queue cannot block shutdown. |
| RC-006..009 | `xray/0075-0076` | `TestConnChecksAbsoluteDeadline`, `TestConnWriteTimeoutKeepsAcceptedPrefixAndPeerAlive`, `TestConnDeadlineResetAcrossHTTPModes`. `TestPacketUpResponseBodyErrorIsTerminal`: a truncated HTTP 200 body cancels upload and is not retried. `TestPacketUpConcurrentCloseDrainsAndJoins`. `TestServeExpiredHonorsCancellation`: canceled calls skip refresh; waiters share one refresh and observe cancellation. |
| RC-010..014 | `rainclash/0026-0027`, `xray/0077` | `TestHealthWakeRechecksOwnSuppressionAndScreen`: another provider cannot bypass suppression or screen-off. `TestHealthCheckCloseJoinsNestedWorkers`. `TestHealthCheckUpdateSnapshotRace`. `TestSiteLockSkipsInnerWithoutSpecialProxy`: INNER bypasses the hook. `TestSessionAlphabetValidation`: duplicate symbols and unsafe placement fail; predefined alphabets remain valid. |
| RC-015..018 | `tool/patch.sh`, `tool/gofmt.sh`, `tool/test.sh`, package lists, CI | Patch fixture covers dependent edits, cancellation pairs, partial prefixes, repeat apply, read-only checks, damaged-tree/missing/empty/cyclic/duplicate profile rejection, missing patches, traversal, CRLF, and a final line without newline. Go format fixture rejects an unformatted untracked file; expanded formatting corrected `xray/0041`. Critical families run under `-race`; mux.cool runs twenty times; CI adds fourteen cross-builds and pinned peer checks. |

## Second pass (RC-019..RC-028)

The pass at `fce67462` reported ten IDs across DNS, XDRIVE, terminal egress,
health checks, Vision and the patch tool. Each was checked against the current
148-patch tree. RC-020 was already held by `xray/0098`, and the RC-024 missing
assignment it described is present in `rainclash/0025`; the real gaps are
closed as follows.

| ID | Carried fix | Regression evidence |
|---|---|---|
| RC-019 | `xray/0121` | Cache, singleflight and stale refresh key answers and flights by the client subnet (`cacheKey` includes a masked ECS prefix). The fix is in the core layer, so every profile carries it. `TestCacheSeparatesECS`, `TestSingleflightSeparatesECS`, `TestStaleRefreshSeparatesECS`. |
| RC-020 | already `xray/0098` | `TestBufferedReadHonorsExpiredDeadlineAndReset`: buffered bytes are not returned after the read deadline. |
| RC-021..022 | `xray/0117`, `xray/0119` | A stuck storage cannot hold `Conn.Close` past the grace and abort bounds, and a stalled reader is reported even when the writer finished. `Client.Close`/`Listener.Close` drain connections on the live context, then cancel and close storage, joining every connection and storage error; dial and discovery joins are bounded too. `TestConnCloseBoundedWithStuckStorage`, `TestConnCloseReportsStalledReader`, `TestClientCloseFlushesBeforeCanceling`, `TestClientCloseJoinsConnectionErrors`, `TestClientCloseReportsStuckDial`, `TestListenerCloseFlushesBeforeCanceling`, `TestListenerCloseReportsStuckDiscovery`. |
| RC-023 | `rainclash/0032` | A missing snapshot no longer reads as an owned transport: `NewDialer`, `WithDomain(nil)` and a pre-owner adapter still run `CheckUnowned`, and dial options skip a nil owner. `TestMissingOwnerStillChecksUnowned`. |
| RC-024 | `rainclash/0033` | The described missing `address = addr` is not in the series. The listener is now reused only for the same egress owner, and the configured address is kept only when both binds succeed, so a failed bind retries. `TestReCreateServerReusesOnlyTheSameOwner`, `TestReCreateServerRetriesFailedBind`. |
| RC-025 | `rainclash/0034` | A running cycle rechecks screen and provider suppression before acquiring a slot and before launching a check, so a mid-cycle change stops the remaining slots. `TestPingCycleStopsOnSuppressionAndScreenOff`. |
| RC-026 | `xray/0118`, `xray/0120` | The server direction reassembles a bounded handshake across TLS records and parses the ServerHello structurally; classification is independent of TCP boundaries and of how the handshake is split into records. `TestServerHelloClassificationIgnoresTCPBoundaries`, `TestServerHelloAcrossRecords`, `TestServerHelloTLS12DoesNotEnableDirect`, `TestClientHelloDoesNotEnableDirect`, `TestServerHelloStopsAtFilterBudget`. |
| RC-027 | `tool/patch.sh`, `tool/patch_test.sh` | Preflight checks paths created by every pending patch against the real target, so an ignored file that would collide fails before mutation; a path deleted earlier in the pending series may be created again. The patch fixture covers an ignored path, a delete-then-create series and target preservation. |
| RC-028 | `xray/0121` | The caller's DNS message is copied before a background refresh or singleflight owns it; `TestBackgroundRefreshOwnsMessage` holds under `-race`. |

Focused closure applied to fresh core, flclash and rainclash trees:
`go test -race` passed for `./dns`, `./transport/xdrive` and
`./transport/vless/vision` in all three, and for `./adapter/provider` and
`./component/dialer` in the rainclash tree. `tool/patch_test.sh`,
`tool/provenance.py --check` and `tool/gofmt.sh` pass. The core and rainclash
profile gates (`tool/test.sh --profile ... --build`, the latter including the
FlClash layer) ended in `series ok`. Pinned Xray 26.11.9 interop passed on the
core profile: mux.cool (0.668s), Finalmask/XHTTP under race (59.696s) and the
REALITY/Vision subset (2.891s). The recorded 42-build matrix below still
covers the earlier 139-patch state.

## Third pass (RC-029..RC-038)

A second independent static pass reported ten IDs across the DNS listener,
DNS request isolation, HTTP provider fallback, health-check admission and the
patch manager. Four follow-up patches close them: `xray/0122` is core, so every
profile carries it, and `rainclash/0035..0037` sit on top of the patches they
harden. The donor patches and the earlier fixes keep their identity in the
historical series; the consolidation then folds each one into its component.

| ID | Carried fix | Regression evidence |
|---|---|---|
| RC-029 | `rainclash/0035` | One `listener` owns each bound socket and its `dns.Server`; `Close` closes the socket before `ShutdownContext`, so the address is released even when `ActivateAndServe` never reached its serving state and `ShutdownContext` answers "server not started". `TestReCreateServerReleasesSocketsBeforeServing` gates both serve goroutines before activation, reloads, and requires both sockets closed, the same address bound again and the abandoned goroutines finished. |
| RC-030 | `xray/0122` | `cacheKey` appends `cd=1` for a Checking Disabled request and `do=1` for a DNSSEC OK request, so an answer that carries DNSSEC records, or skips validation, is not served to a request with the other policy. `TestCacheSeparatesDNSSECFlags`, `TestSingleflightSeparatesDNSSECFlags`, `TestStaleRefreshSeparatesDNSSECFlags`. |
| RC-031 | `rainclash/0036` | `HTTPVehicle.headerFor` gives the provider's headers to the main address only. A fallback is another origin by scheme, host and effective port; it gets no configured headers, including over an https to http downgrade. `TestHTTPVehicleDoesNotForwardHeadersToAnotherOrigin`, `TestHTTPVehicleKeepsHeadersOnOneOrigin`, `TestFallbackHeaderPolicyIsPerOrigin`. |
| RC-032 | `rainclash/0036` | `logURL` prints scheme and host and a digest of the path when there is one, so a subscription token in the path is as private as one in the query while two endpoints of one host stay distinguishable. Every attempt, warning, final error and `lastUrl` uses it. `TestLogURLRedactsPathCredentials`, `TestLastURLRedactsPathCredentials`. |
| RC-033 | `rainclash/0035` | A server is reused only for the same owner and while every listener is still serving (`Server.live`): a listener that returned on its own invalidates the address, and `serveOwned` reports a listener only after the owner tracked it. `TestReCreateServerRebuildsADeadListener` closes the datagram socket behind the server and requires the next reload to bind both again. |
| RC-034 | `xray/0122` | `ecsKey` keys the RFC 7871 family with the prefix, validates the mask against that family, unmaps only family 1, and gives a malformed option its own key instead of a shared `ecs=invalid`. `TestECSKeyValidatesFamilyAndPrefix` covers mapped family-1 values, a family-2 128-bit prefix, a mask wider than its family and an address of the other family. |
| RC-035 | `rainclash/0037` | The admission point is `admit`: the screen and suppression policy is read and the task is registered under the lock that `SetScreenOff` and `SetAutoHealthCheckSuppressed` take for writing. A check admitted before a change may finish; a change that has returned cannot be followed by a newly admitted check. `TestAdmissionIsSerializedWithPolicyChanges` holds the policy lock across an admission attempt and then sets suppression; `TestAdmissionRegistersOnlyAnAdmittedTask`; the existing `TestPingCycleStopsOnSuppressionAndScreenOff`. |
| RC-036 | `tool/patch.sh`, `tool/patch_test.sh` | `verify_base` compares the target `HEAD` with `MIHOMO_COMMIT` from `base.env` before every `check`/`status`/`apply`/`revert`; `--allow-base-mismatch` is the explicit rebase mode. The fixture covers a foreign HEAD (rejected, target unchanged) and the explicit mode. |
| RC-037 | `rainclash/0036` | `MaxFallbackURLs` caps the accepted mirrors at 8, so the per-attempt timeouts bound a read by 9 attempts, and `fallbackBudget` (2 minutes) bounds the read across all of them; a cancelled or expired budget stops the walk before the next address. `TestHTTPVehicleTotalBudgetBoundsTheRead`, `TestParseFallbackURLsCapsMirrors`. |
| RC-038 | `rainclash/0035` | Reload no longer calls an unbounded `Shutdown` under `serverMu`: `listener.Close` closes the socket, asks `ShutdownContext` with `dnsShutdownTimeout` and waits for the serve goroutine under the same deadline. `TestReCreateServerReleasesSocketsBeforeServing` asserts the reload returns inside the bound with serve goroutines that never start. |

Negative checks reproduce each defect against its fix: dropping the socket close
from `listener.Close` fails the RC-029 test; making reuse ignore a dead listener
fails RC-033; restoring the pre-`0122` `cacheKey` fails all three DNSSEC tests;
admitting a check outside the policy lock fails RC-035; forwarding headers to a
mirror fails RC-031; restoring the path in `logURL` fails RC-032. The `dns`,
`component/resource`, `adapter/provider` and `rules/provider` tests passed under
`-race` in a fresh rainclash tree, and `./dns` also passed in a fresh core tree.
`go build ./...` and `go vet` of the changed packages passed on the same
rainclash tree; `tool/patch.sh check` validated 112 core, 115 flclash and 152
rainclash patches on a pristine `v1.19.34` clone; `tool/patch_test.sh` and
`tool/provenance.py --check` passed. This closes the ten reported defects; it is
not the 23-item completion checklist and does not extend the 42-build or interop
matrices to 152 patches.

## Current verification (139 patches, wave 34)

All three profiles passed the strengthened clean-profile gate: selected regular
tests, selected race packages twice, mux.cool race twenty times, nested smux
ownership race one hundred times, the full XHTTP inbound matrix three times
under race, and `with_gvisor` full builds; every log ends in `series ok` with no
failed-package or data-race record. The 42-build matrix passed in fresh isolated
profile trees: three profiles, seven OS/architecture targets each, default and
`with_gvisor` tags, strict failure propagation; host passed `CGO_ENABLED=0 go test .`; `go list` confirms local smux.

Govulncheck v1.10.0 with `with_gvisor` reported zero reachable or imported
vulnerabilities, plus four advisories in required modules whose affected symbols
are not called. This is graph-specific, not a blanket security guarantee.

Live pinned Xray 26.11.9 interop passed on the current 139-patch rainclash
series in a fresh checkout: mux.cool, XHTTP modes, FinalMask
TCP/UDP/mismatch/UDPHop, and the supported REALITY/Vision mask subset.
All three commands passed individually (0.456s, 59.351s, 2.878s).

The current-series mux.cool fault soak passed for 30 minutes under race with
128 workers: 1,305,360 iterations, 1,087,691 echoes, 24,022 intentional carrier
kills, zero unexpected errors, goroutines two to four (baseline+8 gate).
This validates the compiled mux.cool test binary, not every engine protocol or
live mutation of its source tree. The generated checkout was regenerated by a
parallel Android build after compilation; the isolated lab gate separately
verified an unchanged current-series source fingerprint.

`0113` fixed the inherited TLSMirror control-server watcher leak. The separate
intermittent stock-V2Ray enrollment timeout remains unresolved; later green and
focused count-10 runs do not prove a causal fix.

## Contract decisions

Finalmask custom TCP authenticates once and wakes all waiters on ready, failure,
or closure. A pre-authentication deadline is recoverable; timing out a partially
consumed handshake terminates that stream. Standalone UDP handshakes share a
ten-second bound; their sixteen-datagram queue drops when full.

XHTTP uses a bounded 32 KiB relay per direction. A successful write transfers
the accepted prefix without acknowledging delivery; clearing a deadline resumes
the same session without duplication. Graceful close waits at most one second,
then reports timeout and aborts outstanding requests; ambiguous uploads are not
retried. Public connections omit `CloseWrite`: packet-up has no independent FIN.

The patch manager validates the whole ordered profile before mutation. Reverse
prefix checks are insufficient: FlClash removes an upstream controller log
change that RainClash restores. Prefixes are reversed and replayed in an
isolated snapshot; unrelated tracked/staged/untracked work is preserved.

## Verified repairs

- `0078-0080`: UDPHop cancels a dial before joining workers, joins its ticker,
  and supports resettable queue deadlines. XDNS modern/legacy and XICMP gain
  deadlines, worker joins, a bounded queue, and short-buffer truncation. XDRIVE
  joins readers, flushers, dials, and discovery before close. Vision
  synchronizes its TLS classifier; a REALITY/Vision race was reproduced. XICMP
  needs `proxy:"-"` so valid configuration is not rejected as missing `domain`.
- `0081-0087`: REALITY memo is bounded to 4096 LRU entries; shared TCP/XUDP
  capacity waiters wake when another pool is idle; packet-up dials before
  allocating and drops duplicates; `intervalRemote` changes destinations on one
  unconnected socket; truncated mux.cool frames differ from clean EOF; stalled
  response writes are interrupted before join; Noise pause/queue is cancelable,
  peer history bounded, and datagram size validated.
- `0088-0108`: XDRIVE preserves accepted bytes on graceful drain, rejects
  conflicting WAL objects, caps local reads at 16 MiB, honors buffered-read
  deadlines, rejects post-cancel Accept and pagination cycles, bounds the
  object-ID cache, and anchors local IO with `os.Root`. Packet-up waits honor
  cancellation; missing sequences fill queues; session cleanup is identity-safe;
  stream close waits for request-body transmission; OAuth/template waiters honor
  cancellation and stale tokens cannot clear newer ones. XHTTP buffers release
  on consumption, retain on graceful close, and discard on abort. Managers close
  terminally, invalid requests allocate no session, padding pauses stop on
  cancellation, and policy state is snapshotted.
- `0109-0114`: Drive listings are bounded to 1024 pages, 65536 raw records, and
  64 MiB payload; templates stop at 65537 matches; ReadDir caps at 65537.
  XHTTP caps split-mode sessions at 4096 and returns 503 at capacity; one
  download owns a session; admission caps packet reservations at 64 MiB and
  concurrent requests at 4096, reserving before decode and shrinking to owned
  bytes. Known-length bodies reserve Content-Length; unknown bodies reserve the
  packet maximum. Zero packet-size minima are rejected.
- `0115`: pinned `metacubex/smux` `writeFrameInternal` published the caller's
  `frame.data` and could return after enqueue on deadline, close, or socket
  error while the sender still read that storage. A minimal MIT-licensed local
  copy copies every nonempty payload before publication; deterministic
  enqueue-barrier tests fail the original on all three early returns and pass
  100 race repetitions corrected. The upstream 8 GiB transfer test timed out;
  its separate 24-hour fake-writer harness is excluded from the local copy.
- `0116`: enrollment control requests and responses are capped at 64 KiB;
  declared oversize is rejected before reading, and unknown/dishonest sizes stop
  at limit+1. Requests return HTTP 413. Valid unknown protobuf fields within the
  limit and true/false replies retain compatibility. Applied-patch regressions
  passed race x100, the full transport race x10, live enrollment both ways
  x10, and the full stock-V2Ray TLSMirror interop matrix under race x3 (47.249s).
  The isolated 140-patch engine gate also passed transport race x3, smux race
  x100 and full inbound XHTTP race x3 with an unchanged 211-file fingerprint.
  These checks do not extend the prior 42-build matrix to 140 patches.
- `rainclash/0028-0030`, `flclash/0003`, `diagnostics/0002`: idle health checks
  release shared ping claims; flow evidence uses the dialed leaf; rejected
  trackers publish no progress; initial rule-provider loads precede `OnRunning`
  while proxy providers stay asynchronous; milliseconds are validated before
  duration conversion.

Mutation/negative checks reproduce each defect without its fix: timer restart
(`0094`), WAL conflict (`0096`), 16777217-byte read (`0097`), buffered read past
deadline (`0098`), post-cancel Accept (`0099`), pagination cycle (`0100`),
post-close requests (`0102`), orphan session (`0103`), symlink/root escape
(`0104`), blocking Sleep (`0106`), shared prefix arrays (`0107`), `0..MaxInt`
panic (`0108`); bounded, not certification.

## Provenance, dependencies, and reproduction

`provenance.toml` records exact patch hashes, paths, imported bytes, separate
comparison snapshots, and own-fix edges. A snapshot is not a historical donor
revision; some old headers never recorded one, and that gap stays explicit.
`consolidation.json` retains retired component provenance; `provenance.py`
checks consolidated hashes and retired-component absence. Some donor revisions
and full OpenVPN subject parity remain unproven. OpenVPN DER RDN order is tested
against OpenSSL `-nameopt sep_comma_plus_space,sname,utf8,esc_ctrl`, not every
ASN.1 type.

The dependency baseline fixed 13 symbol-reachable advisories (gobwas/ws 1.4.0,
brotli 1.1.1, compress 1.17.9, x/net 0.35.0, x/text 0.22.0) to 1.5.0, 1.2.7,
1.20.2, 0.64.0, and 0.44.0; the x/net bump also carries x/crypto 0.60.0,
x/sys 0.50.0, x/sync 0.25.0 and x/tools 0.52.0. Go 1.26 is the security
baseline; application and CI use Go 1.27. Modern vet exposed dynamic formatting,
fixed with constant `%s` wrappers rather than disabling vet. This reflects live
advisory data, not a guarantee of no future vulnerability.

Go applies `replace` only in the **main module**. The generated engine's
`go.mod` selects `./third_party/smux` for standalone engine tests and builds.
When the application imports that engine, its main module must also select
`github.com/metacubex/smux => ./mihomo/third_party/smux`; the dependency's
replacement is ignored. Neither module cache is edited.

```bash
# From rain-core/:
bash -n tool/*.sh
tool/patch_test.sh
python3 tool/provenance.py --check
tool/test.sh --profile core --build
tool/test.sh --profile flclash
tool/test.sh --profile rainclash
tool/xray_interop.sh
bash tool/security.sh --target ../core/mihomo

# From the generated engine (core/mihomo/):
(cd third_party/smux && go test -race -count=100 -timeout=60s ./...)
go test -race -tags with_gvisor -run '^TestInboundVless_XHTTP$' -count=3 -timeout=600s ./listener/inbound/

# From the application Go module (core/):
CGO_ENABLED=0 go test .
go list -m github.com/metacubex/smux
```

Run `tool/xray_interop.sh` without `--target` for a disposable checkout: its
setup edits module requirements, so a caller-owned target is not read-only.
The lab gate (`python3 -I tool/rain_lab/engine_checks.py` from the application
root) instead accepts a prepared target and writes per-check evidence to a new
output directory; see the lab README for arguments and fingerprint scope.

Stock Xray 26.11.9 panics when REALITY is combined with its custom, fragment,
or XMC server wrappers because `reality.Server` asserts `CloseWriteConn` and the
wrapper lacks `CloseWrite`. This is external-peer failure, not a rain-core
success. Reproduce with
`XRAY_BIN=/path/to/xray go test -race -run '^TestXrayFinalMaskReality$' ./adapter/`.
The peer source is commit `676eaf66f8f05d4d558ee7a74b4736623d3feeb9`; archive
checksum `b651f7e1d9966ee2c1b1ee1bf8b52c72771824d3065dce96bbc8bcc19ed95f82`.

## Open caveats

- `0113` does not fix the intermittent stock-V2Ray TLSMirror enrollment timeout.
  A blocked `AddHandler` reproduced the donor's asynchronous registration window,
  proving that window, not timeout causation.
- Native Windows/macOS/Android runtime, gomobile AAR/NDK, VPN/TUN, and system
  service behavior are unavailable or unperformed; cross-builds are not runtime.
- The 30-minute soak exercises mux.cool fault handling, not all transports,
  arbitrary network schedules or native runtime lifecycle.
- The shared generated-tree lab gate failed when files changed during its run;
  its fingerprint mismatch and missing-source preflight reject that evidence.
  The isolated current-series rerun passed transport race (three repetitions),
  smux race (100) and complete inbound XHTTP race (three); the scoped fingerprint
  stayed unchanged across all 210 covered files.
- XHTTP admission is per handler and charges logical sizes, not exact RSS;
  parser, lower-layer, and cross-protocol buffers are outside it, and overload
  fails explicitly rather than guaranteeing progress.
- `os.Root` does not cover bind mounts, special files, or local-writer hard
  links; a shared writable directory is not an adversarial sandbox. Drive listing
  budgets are per listing, not a process-wide memory bound.
- Interop excludes documented stock REALITY custom/fragment/XMC cases;
  aggregate session/queue budgets, longer faults, and arbitrary network
  schedules remain open.

## Consolidation to component patches

The 152-patch development series was regrouped into 37 component patches
(26 core, 2 flclash, 9 rainclash) without changing a source byte; the active
series adds `core/0113` for OpenVPN buffers, `core/0170` for adaptive relay,
`core/0180` for MMDB lifecycle, `core/0190` for FakeIP pool state,
`core/0191` for engine lifecycle, `core/0192` for low-memory QUIC windows and
`core/0193` for GEO list lifetime.
The
historical series is the annotated tag `series-152`; `consolidation.json`
records every component patch with the hashes, files and source claims of the
historical patches that formed it.

The table below compares the 37-patch consolidation only, before `core/0113`,
`core/0170`, `core/0180`, `core/0190`, `core/0191`, `core/0192` and `core/0193`.

| Profile | Historical tree | Consolidated tree |
|---|---|---|
| core | `547a9170d7e83e8094f3a3da9f0339b962114f3c` | `547a9170d7e83e8094f3a3da9f0339b962114f3c` |
| flclash | `f7672ed3abbac1f10fccd193fdecff2dedc98b2f` | `f7672ed3abbac1f10fccd193fdecff2dedc98b2f` |
| rainclash | `3126fee9fcff7db0d24b2ac4f7c0a5521ec8de8a` | `3126fee9fcff7db0d24b2ac4f7c0a5521ec8de8a` |

The hashes are `git write-tree` after `git add -A` in a fresh `v1.19.34`
checkout with the profile applied. A hunk belongs to the component that owns
most of its final lines; `xray/0030` is the only historical patch split across
two components (XDRIVE and Mux.Cool). The layer order
core -> flclash -> rainclash is unchanged, and so are the tests.

## Fourth pass (RC-044..RC-045)

A review of the consolidation itself reported two metadata defects. Neither
changes the engine; the applied trees below are the same.

| ID | Fix | Evidence |
|---|---|---|
| RC-044 | `consolidation.json` listed `xray/0089` and `diagnostics/0004`, which never existed in the repository or in `series-152`; both records were removed. `tool/provenance.py --check` now verifies the historical inventory against the tag: the unique component count equals `historical_patches`, every component's SHA-256 and file list match `series-152:patches/...`, and a cross-group duplicate is allowed only where `split_components` declares it. `tool/equivalence.sh` and a CI step replay both series and compare `git write-tree` per profile. | The check passes on the 152 real patches; a tampered component hash, a wrong count and an undeclared duplicate each fail it. `tool/equivalence.sh`: core `547a9170…`, flclash `f7672ed3…`, rainclash `3126fee9…`. |
| RC-045 | XDRIVE's three patches collapsed into `core/0050-xdrive.patch`: `0051` was tests only and `0052` held one implementation file, so a shutdown fix would have touched several patches that claimed separate ownership. The RainClash product bucket collapsed into `rainclash/0080-product-config.patch` for the same reason. | Trees unchanged; the same three hashes above. |

## Fifth pass (RC-046..RC-056)

A fresh static pass over the applied `rainclash` tree found configuration-driven
allocation and panic paths in Finalmask, an inbound Vision direction regression,
a dependency advisory and two vet failures:

| ID | Fix | Evidence |
|---|---|---|
| RC-046 | Vision `FilterTLS` classifies ClientHello/ServerHello by handshake type on either direction instead of assuming Read=server and Write=client, restoring inbound server Vision classification. | `TestInboundDirectionClassifiesClientThenServerHello`, existing Vision filter tests; `go test ./transport/vless/vision`. |
| RC-047 | `header-custom` bounds item, transform, delay and measured sizes (`maxCustomBytes`, checked U64 conversion) and rejects oversized `rand`/`packet`/`delay` configs before allocation or evaluation. | `TestMeasureRejectsOversizedTransform`, `TestMeasureItemRejectsOversizedRand`, `TestEvaluateExprRejectsAmplification`, `TestNewTCPRejectsOversizedRandAndDelay`. |
| RC-048 | `udphop` caps interval seconds so `IntervalMax+1` and duration multiplication fit, rejects invalid direct `Config` values, and clamps the draw. | `TestNewConnRejectsOversizedInterval`, `TestIntervalAtUpperBoundIsPositive`. |
| RC-049 | `RandBetween` uses checked `big.Int` spans, handles `crypto/rand` errors and never dereferences a nil result or overflows `to-from`. | `TestRandBetweenWideRangeDoesNotOverflow`. |
| RC-050 | Sudoku custom table lists are capped and the process-global table cache is a bounded FIFO instead of an unbounded `sync.Map`. | `TestCustomTableListIsBounded`; `go test ./transport/finalmask/sudoku`. |
| RC-051 | Custom UDP peer state is capped at 1024 entries (evicting the oldest expiry) and the unused standalone-server store is removed. | `TestStateStoreIsBounded`; `TestUDPStandaloneConcurrentHandshake`. |
| RC-052 | XMC derives RSA keys lazily with a bounded cache and reuses the parsed server key instead of deriving during profile parse and parsing PKCS#1 per accepted connection. | `TestDeriveRSAKeyIsCached`, `TestNewIsLazy`; `go test ./transport/finalmask/xmc`. |
| RC-053 | Bumped `golang.org/x/net` to 0.64.0 in the engine security-baseline patch and host module, closing GO-2026-7051; dependent x/ modules follow. | `govulncheck v1.10.0 -tags with_gvisor ./...`: no vulnerabilities found; `CGO_ENABLED=0 go test .` and `go vet .` in `core/`. |
| RC-054 | `InheritHealth` populates `p.extra` directly instead of copying an initialized `xsync.Map`; REALITY initializes `atomic.Bool` without returning a copy. | `go vet -tags with_gvisor ./...` clean; `go test ./adapter/provider ./component/tls`. |
| RC-055 | MASQUE H2/H3 parse connect URI templates with `uritemplate.New` and return an error instead of panicking through `MustNew`. | `TestInvalidURITemplateReturnsError`. |
| RC-056 | Legacy xdns computes each zone's maximum payload and rejects too-large writes instead of silently dropping them; udphop dedupes and caps remote port ranges. | `TestLegacyMaxPayloadFitsQueryName`, `TestLegacyWriteRejectsOversizedPacket`, `TestNewDedupesRemotePorts`. |

Checks run after the edits on a fresh `rainclash` tree: targeted `go test` and
`go test -race` for the changed Finalmask, Vision, MASQUE, provider, TLS, DNS
and resource packages; `go vet -tags with_gvisor ./...`; `govulncheck`;
`provenance.py --check`; `gofmt.sh`; and the host module's `CGO_ENABLED=0 go
test .` and `go vet .`. These are targeted checks, not a full profile matrix
or release-candidate run.
