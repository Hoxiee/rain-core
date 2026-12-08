# Composition audit of rain-core

The audit starts at rain-core `97c6d3ee76c83b50ecf9795d7aad5d1b15acc30f` on mihomo
`0455d0d28c4526937380505153e65a843d8612e8` (`v1.19.34`). RC-001–RC-018 are fixed in the carried
series and tooling. The table identifies the regression that verifies each result; this is not a
claim that every donor patch or every network/platform combination has been exhaustively audited.

## Findings

| ID | Result | Carried fix | Regression evidence |
|---|---|---|---|
| RC-001 | Fixed | `xray/0074` | `TestTCPHandshakeWaitClose`, `TestTCPReadBeforeWriteDeadline`, `TestConcurrentHandshakeAndClose`; covers the symmetric server wait and `CloseWrite`. |
| RC-002 | Fixed | `xray/0074` | `TestUDPStandaloneConcurrentHandshake`: 32 writers share one destination handshake and all complete. |
| RC-003 | Fixed | `xray/0074` | `TestUDPReadBufferBounds`: prefix and standalone server return only copied bytes, including a zero-length buffer. |
| RC-004 | Fixed | `xray/0074` | `TestUDPPeerStateIsolation`: no last-peer fallback; concurrent peer reads/writes run under `-race`. |
| RC-005 | Fixed | `xray/0074` | `TestUDPStandaloneDeadlinesAndClose`: changed deadlines release waiters and a saturated receive queue cannot prevent shutdown. |
| RC-006 | Fixed | `xray/0075` | `TestConnChecksAbsoluteDeadline`, `TestConnWriteTimeoutKeepsAcceptedPrefixAndPeerAlive`, `TestConnDeadlineResetAcrossHTTPModes`; active HTTP requests survive a local deadline/reset. |
| RC-007 | Fixed | `xray/0075` | `TestPacketUpResponseBodyErrorIsTerminal`: a truncated HTTP 200 body cancels the upload, reaches `Close`, and is not retried. |
| RC-008 | Fixed | `xray/0075` | `TestPacketUpConcurrentCloseDrainsAndJoins`, existing tail-delivery/in-flight tests: graceful drain has an error result, abort cancels and joins all uploads. |
| RC-009 | Fixed | `xray/0076` | `TestServeExpiredHonorsCancellation`: already canceled calls do not start refresh; cancellation while waiting returns the context error. Refresh waiters share one background operation. |
| RC-010 | Fixed | `rainclash/0026` | `TestHealthWakeRechecksOwnSuppressionAndScreen`: releasing another provider cannot bypass suppression or screen-off state. |
| RC-011 | Fixed | `rainclash/0026` | `TestHealthCheckCloseJoinsNestedWorkers`: close waits for a worker even after that worker observes cancellation; new work is rejected after closure. |
| RC-012 | Fixed | `rainclash/0026` | `TestHealthCheckUpdateSnapshotRace`: immutable proxy snapshots and copied options tolerate simultaneous refresh and checks. |
| RC-013 | Fixed | `rainclash/0027` | `TestSiteLockSkipsInnerWithoutSpecialProxy`: INNER bypasses the hook even without `SpecialProxy`; external traffic still reaches it. |
| RC-014 | Fixed | `xray/0077` | `TestSessionAlphabetValidation`: duplicate symbols and unsafe placement characters fail; predefined alphabets remain valid. Neutral bounds also apply in the core profile. |
| RC-015 | Fixed | `tool/patch.sh` | `tool/patch_test.sh`: dependent additions/modifications, a cancellation pair, partial prefixes, repeat apply, read-only checks and strict damaged-tree rejection. |
| RC-016 | Fixed | `tool/patch.sh` | The same fixture rejects missing/empty/cyclic/duplicate profiles, missing patch files and traversal; covers CRLF and a final line without newline. |
| RC-017 | Fixed | `tool/gofmt.sh` | The fixture rejects an unformatted untracked Go file. Expanded formatting found an actual unsorted import in `xray/0041`, now corrected. |
| RC-018 | Fixed | `tool/test.sh`, package lists, CI | Critical families run under `-race`, including pingconfig/resource and Vision. Mux.Cool retains twenty repetitions. CI adds fourteen library cross-build combinations and pinned peer checks. |

The health-check path combines a Prizrak-derived ping-config implementation with RainClash scheduling.
The patch headers, rather than a subsystem label alone, identify its provenance.

## Additional verified repairs

- `xray/0078` makes UDPHop close cancel a hopping dial before joining workers, removes socket I/O
  from its state lock, joins the ticker, and implements queue deadlines that can be reset.
- The same patch implements actual deadlines and worker joins for XDNS modern/legacy and XICMP.
  Modern XDNS writes enter a bounded queue; a full queue waits only until its deadline or closure.
  Sudoku truncates one datagram into a short caller buffer. Shared packet-connection contract
  tests exercise these wrappers alongside custom and noise.
- `xray/0079` joins XDRIVE reader/discard/flush workers, outstanding client dials and listener
  discovery before closing storage. Oversized inline segments are checked before parallel fetches
  start, so validation cannot abandon already launched workers.
- `xray/0080` synchronizes Vision's TLS classifier across reads/writes. A real REALITY/Vision echo
  under the race detector exposed the inherited mihomo race. The peer harness now uses
  `cmd.Wait`, which also waits for output-copy workers before inspecting their buffer.
- The pre-existing `rainclash/0025` ownership patch needed `proxy:"-"` on XICMP's internal domain
  field. Without it, the decoder rejected a valid XICMP configuration as missing `domain`.
  The existing `TestAcceptsXraySettings` verifies the correction.

## Contract decisions

Finalmask custom TCP authenticates once and wakes all waiting operations on ready, failure or
closure. A deadline before authentication starts is recoverable. Timing out a partially consumed
handshake terminates that authentication stream; it cannot safely be resumed. Standalone UDP
handshakes have a ten-second upper bound and are shared by destination. Its sixteen-datagram
receive queue drops incoming datagrams when full, preserving handshake/control progress.

XHTTP uses a bounded 32 KiB relay per direction. Successful writes transfer ownership of an
accepted prefix into that relay, as a socket send buffer does; they do not acknowledge server
delivery. Clearing a deadline resumes the same HTTP session without duplicating that prefix.
A packet-up close waits at most one second for graceful completion, then reports a timeout and
aborts outstanding requests. Read failures, response-body failures and incomplete drains remain
observable. No automatic retry follows an ambiguous upload. The public connection continues to
omit `CloseWrite`: packet-up has no independent FIN marker, so advertising half-close would give
the caller a false capability.

The patch manager validates the entire ordered profile before mutating the target. Independent
reverse checks are insufficient even as a prefix heuristic: the FlClash layer removes an upstream
controller log change and RainClash later restores it. A later patch can therefore reverse-match
an earlier state without being applied. Candidate prefix lengths are checked by reversing that
whole prefix and replaying the whole series in an isolated snapshot. Unrelated tracked/staged and
nonignored untracked work is preserved; corruption of the series is an error during revert too.

## Reproducing verification

```bash
bash -n tool/*.sh
tool/patch_test.sh
python3 tool/provenance.py --check
tool/test.sh --profile core --build
tool/test.sh --profile flclash
tool/test.sh --profile rainclash
tool/xray_interop.sh
```

All three profile runs passed locally on Linux amd64 with Go 1.27.2, including the expanded
`with_gvisor` race suites and the twenty Mux.Cool repetitions. The final RainClash profile also
includes the pre-existing `0024`/`0025` patches. The CI pin remains Go 1.27.1.

`tool/compile.sh` passed for Linux/Windows/macOS amd64 and arm64 and Android arm64, with empty
build tags and with `with_gvisor` (fourteen combinations). These are CGO-disabled library
cross-builds; they do not prove native runtime, Android gomobile/NDK integration, TUN or system
service behavior on those platforms.

```bash
python3 tool/compare.py --rain-target /tmp/patched-mihomo --out /tmp/core-comparison
```

The identical bounded probes produced this result on the pinned sources in `provenance.toml`:

| Probe | rain-core | mihomo v1.19.34 | Prizrak `2c12a6860d436fa150eaac74ca2a35b3f80cb5d9` |
|---|---|---|---|
| Read-before-write then close | Pass | Finalmask absent | Reproduced hang |
| UDP read-buffer bound | Pass | Finalmask absent | Reproduced invalid count |
| Blocked XHTTP deadline/reset | Pass | Reproduced failure | Reproduced failure |
| Duplicate session alphabet | Pass | Reproduced acceptance | Reproduced acceptance |

Prizrak's audited custom TCP file is byte-identical to the imported Rain implementation before
hardening. Pinned Citrus and Veles sources also retain callback-only XHTTP deadlines, ignored
response-body errors and a successful return after a bounded close cancellation; Veles' close
implementation differs in how it waits. These comparisons identify shared defects without
assuming that every file in those forks is identical.

## Stock Xray limitations

The checksum-pinned Xray 26.11.9 peer passed TCP Finalmask, UDP masks, mismatched-mask rejection,
actual UDPHop socket rotation, Mux.Cool, and REALITY/Vision without a mask and with Sudoku.
The supported REALITY/Vision cases also passed three repetitions under `-race` after the Vision
repair. `tool/xray_interop.sh` runs those combinations explicitly.

Stock Xray 26.11.9 itself panics with REALITY combined with its custom, fragment and XMC server
wrappers: `reality.Server` asserts `reality.CloseWriteConn` and the wrapper lacks `CloseWrite`.
The failure occurs inside the external server, before a usable connection exists. It is not
reported as a rain-core success and the stock executable is not silently patched. Reproduce the
unsupported combinations with:

```bash
XRAY_BIN=/path/to/xray go test -race -run '^TestXrayFinalMaskReality$' ./adapter/
```

The stock peer source is pinned to Xray commit `676eaf66f8f05d4d558ee7a74b4736623d3feeb9`.
The binary archive checksum is `b651f7e1d9966ee2c1b1ee1bf8b52c72771824d3065dce96bbc8bcc19ed95f82`.

## Provenance boundary

`provenance.toml` records exact patch hashes, changed source paths, the imported patch bytes at
the audited Rain revision, separately pinned comparison snapshots, and the own-fix edges. A
comparison snapshot is not presented as the historical donor revision of an import. Some old
patch headers never recorded that revision, and their historical gap remains explicit. Replacing
it with the donor's current HEAD would create false provenance.

The extra risk areas from the supplied audit are included in ordinary/race coverage where the
packages are portable: REALITY/ML-KEM/ML-DSA/ECH, XHTTP, Finalmask, Mux.Cool, XDRIVE, MASQUE,
Freedom/fragment, sniffing and provider resource handling. Coverage is evidence for the exercised
contracts; it does not certify arbitrary configurations, network loss/reload schedules or every
possible interleaving. The current native application has no CGo implementation; its Android FFI
is generated by gomobile and remains a separate native integration check.
