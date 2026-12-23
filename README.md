# Rain Core

Rain Core (rain-core) is the official patched [mihomo](https://github.com/MetaCubeX/mihomo)
(Clash Meta) core of [RainClash](https://github.com/Hoxiee/RainClash), a free and open-source proxy
client for Android, Windows, macOS and Linux. It is a reviewable patch series that turns a clean
mihomo checkout into the proxy engine the application ships, adding client-side Xray compatibility
(VLESS REALITY, Vision, XHTTP, mux.cool), diagnostics and RainClash host integration. The upstream
tree stays unmodified and every behaviour is a component patch that can be rebased or deleted on
its own. The active series is 52 patches: 37 consolidated from the historical 152-patch
development series (tag `series-152`), plus `core/0113` for OpenVPN datagram buffers,
`core/0170` for adaptive relay buffers, `core/0180` for MMDB reader lifetime,
`core/0190` for FakeIP pool state, `core/0191` for TUN, provider, TUIC and
Hysteria2 Realm lifecycle, `core/0192` for low-memory QUIC windows,
`core/0193` for GEO list lifetime and `core/0072` for the XHTTP packet-up window.
The post-consolidation stability components add `core/0203` for gRPC stream
cancellation, `core/0204` for inbound address bounds, `flclash/0021` for TUN
settings locking, and `rainclash/0081`–`0084` for DNS failure responses, probe
admission, provider health inheritance and atomic resource caches.
`core/0073` (HTTP/2 flow governor, session bounds and dial coalescing) is generic XHTTP engine
work and now lives in the core layer instead of the RainClash layer. `consolidation.json` maps
the 37 consolidated components back to their sources.

| | |
|---|---|
| What it is | A patch series on a pinned mihomo base, not an unmergeable fork |
| Consumed by | RainClash; the `core` profile also applies to any mihomo host |
| Verified by | the [rain-lab](https://github.com/Hoxiee/RainClash/tree/dev/tool/rain_lab) harness: import -> Core parse/apply -> TCP and UDP against stock Xray and sing-box peers |
| Upstream base | mihomo `v1.19.35`; the exact commit is pinned in `base.env` |
| Update cadence | A new upstream tag is rebased, tested and released within 1–3 days |
| License | GPL-3.0, like mihomo |

The dependency direction is explicit:

```
core  ->  flclash  ->  rainclash
```

- **core** — Xray compatibility and neutral diagnostics. It has no FlClash or RainClash references
  and applies to a clean mihomo checkout on its own.
- **flclash** — the FlClash host integration on top of core, plus the small adaptation that moves
  the finalmask `features.CMFA` guard to FlClash's `features.Android`.
- **rainclash** — RainClash product logic on top of FlClash: external adapters, proxy metadata, dial
  hooks, health scheduling, diagnostics, site lock, policy hooks, direct split, geo digests and
  listener plumbing. Each concern is a separate patch.

The profiles are the source of truth. A host layer never moves into core, and a core patch is
never appended after a host patch.

## Base

`base.env` is the only source of truth:

```
MIHOMO_TAG=v1.19.35
MIHOMO_COMMIT=af0c8cd6fe314e01cad8bb6bfbe3df717262a1a0
```

All patches are generated against that tag. A core bump starts by changing `base.env`, replaying
the profiles, and fixing the first patch that no longer applies.

## Upstream tracking

The series follows mihomo releases and stays deliberately close to upstream:

1. A new upstream tag moves `base.env` to its tag and commit.
2. The profiles are replayed; patches upstream made obsolete are deleted, the rest are rebased.
3. `tool/test.sh` runs every profile; CI builds `core` and runs the Xray interop suite.
4. The new base is released as `v<MIHOMO_TAG>-rain.1`.

A new upstream base is normally rebased, tested and released within **1–3 days** of the upstream
tag. Fixes on an existing base ship as `-rain.N` under the same checks. If a rebase is blocked, the
series stays on the previous base: `base.env` always names the base a checkout actually builds.

## Versioning

The series is tagged `v<MIHOMO_TAG>-rain.<N>`, anchored to the upstream base: the patches are
generated against one mihomo commit and do not apply to another.

- `v1.19.34-rain.1` — the first rain-core release on mihomo `v1.19.34`.
- `v1.19.34-rain.2` — a later release on the same base, with fixes or new patches.
- `v1.19.34-rain.3` — Xray import validation, IP protocol rules, a gofmt-clean series and the CI matrix.
- `v1.19.34-rain.4` — the second and third audit passes, the 44-patch consolidation,
  low-memory QUIC windows and GEO list lifetime.
- `v1.19.34-rain.5` — XHTTP packet-up write slots and a 24-seq response window, low-memory
  XHTTP bounds, the generic XHTTP extensions moved into `core`, and the cross-core benchmark.
- `v1.19.35-rain.1` — a new base; the revision counter restarts.

A release candidate is `v1.19.34-rain.2-rc.1`. This is not plain semver precedence: the `-rain.N`
suffix orders releases of the patch series on a base, and a base bump starts a new version line
instead of claiming compatibility. The mihomo tag itself stays in `base.env`, and hosts report it
next to the series version.

`git describe` is the source of truth. A checkout exactly on a tag reports `v1.19.34-rain.1`;
commits after it report `v1.19.34-rain.1+N.g<sha>`, and uncommitted patches add a `dirty`
build-metadata item. A checkout without tags falls back to the commit hash.

## Releases

Pushing a `v<MIHOMO_TAG>-rain.<N>` tag runs `.github/workflows/release.yml`: it tests the `core`
profile on a fresh checkout of `base.env`'s commit, cross-compiles the mihomo entry point with
`with_gvisor`, and publishes one GitHub release. Android targets use the runner's NDK toolchain
(cgo, API 21); every other target stays `CGO_ENABLED=0`:

| Asset | Contents |
|---|---|
| `mihomo-<os>-<output>-<tag>.gz`, `mihomo-windows-<output>-<tag>.zip` | neutral `core` binary for any host |
| `mihomo-<tag>-source.tar.gz` | materialized `core` tree for Go clients |

`<output>` follows upstream naming: `amd64` is `GOAMD64=v3`, `amd64-v1` through `amd64-v3` name the
levels explicitly, and `amd64-compatible` keeps the older `v1` name. The set covers Linux, macOS,
FreeBSD, Windows and Android (386, amd64, armv7, arm64-v8). `constant.Version` carries the release
tag, so `mihomo -v` identifies the series, and `checksums.txt` lists the SHA-256 of every asset. A
manual dispatch of the `release` workflow rebuilds an existing tag.

Only the neutral `core` profile is published. `flclash` and `rainclash` stay source layers for
their own hosts: FlClash applies `flclash`, and RainClash builds the `rainclash` profile inside the
application and verifies the resulting `RainClashCore` by manifest hash, so it does not consume a
standalone release binary.

```bash
tag=v1.19.34-rain.5
curl -LO "https://github.com/Hoxiee/rain-core/releases/download/$tag/mihomo-linux-amd64-$tag.gz"
gunzip "mihomo-linux-amd64-$tag.gz"
chmod +x "mihomo-linux-amd64-$tag"
./"mihomo-linux-amd64-$tag" -v
```

Android archives are PIE executables built with the runner NDK (cgo, API 21); RainClash itself
links the core into the application instead. macOS archives are not notarized, so Gatekeeper needs
`xattr -d com.apple.quarantine <binary>` before the first run.

## Using from another client

The published core is not RainClash-specific. Pick the integration that matches the client:

1. **Drop-in binary** — a client that spawns a mihomo binary (Clash Verge Rev, a server, a script)
   can replace it with the unsuffixed `core` archive. Upstream mihomo's flags, configuration and
   controller API stay compatible, and additions are backward compatible; `mihomo -v` reports the
   rain tag and build time.
2. **Patch an existing mihomo build** — check out the commit in `base.env` and apply the `core`
   profile before building:
   `tool/patch.sh apply <mihomo-checkout> --profile core`. The layer adds Xray compatibility and
   diagnostics and has no RainClash code dependency.
3. **Embed as a Go module** — extract `mihomo-<tag>-source.tar.gz` (it contains a `mihomo/` tree)
   and use it as a module replacement from the client's own main module. The smux replacement and
   the requirement notes in [Consuming from RainClash](#consuming-from-rainclash) apply the same
   way.

The `core` profile keeps upstream's CLI, configuration keys and `features.CMFA`; the `flclash`
layer exists only because FlClash swaps that constant for `features.Android`. Host layers never
enter `core`, so another client can take the neutral layer without adopting RainClash product
logic.

## Layout

```
patches/
  core/                     mihomo v1.19.34 plus Xray compatibility and diagnostics
  flclash/                  FlClash host integration and feature.Android adaptation
  rainclash/                RainClash product layers
consolidation.json          historical component map: hashes, files and source claims
profiles/
  core.txt                  core layer
  flclash.txt               core + flclash
  rainclash.txt             flclash + rainclash
tool/
  patch.sh                  list / status / check / apply / revert
  test.sh                   fresh checkout + apply + go test
  bench.sh                  cross-core XHTTP packet-up benchmark
  bench/                    public benchmark file copied into each target
  equivalence.sh            replay series-152 and the active series, compare trees
  packages.txt              packages exercised by test.sh
base.env                    upstream pin
```

Each patch is a component, not a step in the development history: a fix belongs in the patch that
owns the code. The historical series is kept at the annotated tag `series-152`; comments inside
the code that say “ClashFest core patch 0027” still point at the donor number, and
`consolidation.json` records which historical patches formed each current one.

## Apply

The target is any mihomo git checkout at the pinned base. The default profile is `rainclash`:

```bash
tool/patch.sh apply ../mihomo --profile rainclash
```

Other commands and profiles:

```bash
tool/patch.sh list   --profile core
tool/patch.sh status ../mihomo --profile flclash
tool/patch.sh check  ../mihomo --profile core
tool/patch.sh revert ../mihomo --profile rainclash
```

`check`, `status`, `apply` and `revert` validate the ordered series in a disposable copy of the
worktree, including nonignored untracked files. They reconstruct a compatible applied prefix and
replay the whole profile before changing the target. This handles dependent patches and repeated
`apply`; damaged or out-of-order trees fail before mutation. The target index is preserved.
Profiles reject missing files, empty expansions, duplicate patches and include cycles. Do not commit
applied patches into the mihomo checkout: the series is the source of truth.

## Test

`tool/test.sh` clones the pinned tag into a temporary directory, applies the selected profile,
adds the `mldsa` module the REALITY patch imports, and runs the patched packages:

```bash
tool/test.sh --profile core
tool/test.sh --profile flclash
tool/test.sh --profile rainclash
tool/test.sh --profile rainclash --keep   # leave the checkout for inspection
tool/test.sh --profile core --build     # also compile every patched package
```

The packages are listed in `tool/packages.txt`. `tool/gofmt.sh` checks tracked and newly added Go
files. `tool/race-packages.txt` covers Finalmask, XHTTP, XDRIVE, MASQUE, DNS, Provider, Tunnel,
TLS, Vision, pingconfig and resource; Mux.Cool additionally runs twenty times under the race
detector. The build uses `with_gvisor`, the tag RainClash ships with. Tests that need an Xray
binary or external network skip themselves. `tool/patch_test.sh` exercises dependent series in
disposable repositories. `tool/equivalence.sh` replays the historical tag and the active series and
requires the same `git write-tree` for every profile; CI runs it against the tag.

`tool/compile.sh` cross-compiles library packages for `GOOS`/`GOARCH` and `BUILD_TAGS`. CI covers
Linux, Windows and macOS on amd64/arm64 plus Android arm64, with and without `with_gvisor`.
Cross-compilation does not run tests on those operating systems.

`tool/xray_interop.sh` runs the mux.cool interop test against a pinned Xray-core release. It
downloads `Xray-linux-64.zip` for `XRAY_VERSION` (default 26.11.9), verifies `XRAY_SHA256`, clones
the base, applies the `core` profile and runs `TestXrayInterop`:

```bash
tool/xray_interop.sh
tool/xray_interop.sh --target ../RainClash/core/mihomo   # existing core-profile checkout
```

The interop script also checks TCP/UDP Finalmask, live UDPHop and the working REALITY/Vision
combinations under the race detector. Stock Xray 26.11.9 panics with REALITY and several server
masks that lack `CloseWrite`; these combinations remain a documented peer limitation.

CI runs the profile matrix with `--build` on the `core` profile and the same interop script in a
separate job. Both reject a tag whose commit differs from `base.env`. Without `MIHOMO_XRAY_BIN`
the Go test skips with an explicit message, so a normal `tool/test.sh` run stays self-contained.

The mux.cool fault suite is part of every run and stays under five seconds.
`transport/muxcool/fault_carrier_test.go` wraps the carrier in a `net.Conn` that injects latency,
deterministic jitter, token-bucket bandwidth throttling, temporary write stalls, short writes and a
partial write failure; its dialer owns the peer side, so a test can produce a clean FIN, a TCP reset
(`SO_LINGER 0`) or a blackholed peer the way a real peer does. `fault_injection_test.go` runs TCP and
UDP sessions at 0/20/250 ms delay (plus 20 ms of jitter), a stall past the frame timeout, short and
partial writes, peer EOF and RST, a server that stops reading, and sibling isolation, and asserts
bounded errors and no panic. `goroutine_leak_test.go` captures `runtime.NumGoroutine` before and
after a mixed TCP+UDP workload with carrier rotation and deadline churn, retries with a bound, and
fails with a `runtime.Stack` dump on growth. No new dependency is required.

The soak is opt-in because it is a wall-clock stress run:

```bash
MIHOMO_SOAK_SECONDS=30 go test -run TestSoak -timeout 180s ./transport/muxcool/
MIHOMO_SOAK_SECONDS=30 MIHOMO_SOAK_WORKERS=128 go test -run TestSoak -timeout 180s ./transport/muxcool/
```

It mixes `MIHOMO_SOAK_WORKERS` sessions (default 128, minimum 100) split between TCP and UDP,
open/close churn, carrier rotation, consumers that trip `ErrSessionOverflow`, UDP datagram drops and
periodic carrier kills. Every successful session must echo its payload, every failure must be one of
the documented errors, and the goroutine count must return to its pre-run baseline.

## Profiles

| Profile | Contents |
|---|---|
| `core` | Xray compatibility, transport hardening and diagnostics |
| `flclash` | core + FlClash host integration and feature.Android adaptation |
| `rainclash` | flclash + RainClash product layers |

`core` is independently usable by any mihomo host. `flclash` keeps the FlClash contract. `rainclash`
is what the RainClash application consumes.

A patch can move down only when its symbols close inside the target layer. `0041` needs `0040`'s
egress types, `0060` needs three `egress` hunks from `0040`, `0050` and `0080` share the
health-check/ping symbols, and `0020` calls `0030`'s dial-failure seam. They stay in `rainclash`
until that cluster is split; `0073` was the only clean core move.

## mux.cool

`core/0060` ports the client from Veles/Prizrak; `core/0061` fixes the draining-carrier close
deadlock. The lifecycle patch keeps that port as the wire source and fixes the transport around it:

| Concern | Detail |
|---|---|
| Downlink backpressure | byte/frame-bounded per-session queues; a slow TCP consumer resets only its session with `ErrSessionOverflow`; UDP drops are counted; pooled buffers are released on overflow/reset/close; End never blocks the read loop |
| Write deadlines | deadline-aware carrier write turn; 30 s whole-frame write timeout closes a stalled carrier; `WriteTo` honors its deadline across the turn and the physical write |
| Pool lifecycle | the carrier dial belongs to the pool, not the caller; waiters of a failed dial share its error; exponential failure backoff; idle carriers of another pool are reclaimed under limiter pressure |
| Xray modes | Xray aliases `concurrency`, `xudpConcurrency`, `xudpProxyUDP443`; TCP-only, UDP-only and Vision+XUDP-only modes; a no-pool block is ignored with a warning |
| Diagnostics | `Pool.Stats` / `MuxCool.Stats` counters without hot-path logging or a RainClash dependency |
| Protocol hardening | server-initiated New is ignored; the uncontended write turn avoids a per-frame timer; fuzz targets, protocol edge tests and benchmarks |
| Xray interop | real Xray-core interop suite, pinned and run in CI |
| Expired write deadline | an already-expired caller deadline is rejected after taking the write turn without closing the carrier |
| Soak and fault injection | fault-injecting carrier (latency, jitter, token bucket, stalls, short/partial writes), deterministic TCP and UDP fault matrix, goroutine-leak check, opt-in soak; fixes a clean-EOF payload drop and a failed carrier still accepting sessions |
| Dial retry contract | the failed-dial tests follow the pool's immediate first retry: the caller may observe the error or the transparent success, with exactly two dials, dial-failure stats matching the attempted dials and the limiter slot released |

### Compatibility

| Feature | Status |
|---|---|
| TCP mux | supported; default `max-concurrency` 8, `max-connections` 128 |
| XUDP, shared pool | `xudp-concurrency: 0` (the historical meaning, same as Xray) |
| XUDP, separate pool | `xudp-concurrency: > 0` |
| TCP-only | `concurrency: 0` with no XUDP pool means no mux at all; with an XUDP pool it means UDP-only |
| UDP-only | `concurrency: 0`, `xudp-concurrency: > 0`; interop-tested |
| Vision + UDP-only mux | allowed; TCP stays plain Vision, the carrier carries only UDP; interop-tested |
| Vision + TCP mux | rejected; Xray breaks such carriers and the parser keeps that rule |
| `xudp-proxy-udp443` | `reject` (default), `allow`, `skip`; the outer mihomo `udp-443: reject` still wins when set |
| GlobalID | derived from `SrcIP:SrcPort`; zero when the source is invalid, which Xray treats as plain UDP |
| IPv4, IPv6, domains | codec golden vectors and unit tests; interop covers IPv4 and domains |
| VLESS transports | mux sits above the transport; interop covers plain TCP and TLS 1.3, unit tests cover REALITY/XHTTP/WS construction |
| XDRIVE, smux | mux.cool over XDRIVE and smux together are rejected, as before |

### Limits

- One carrier is one physical TCP connection. Transport-level head-of-line blocking cannot be
  removed by the client without changing the wire protocol.
- Mux.Cool has no per-stream window. A TCP consumer more than 256 KiB behind is reset with
  `ErrSessionOverflow` instead of stalling every sibling; the caller sees the error, and TCP data
  is never silently dropped or reordered. The carrier-wide budget defaults to 4 MiB.
- UDP overflow drops the datagram (the protocol's lossy mode) and increments the drop counter.
- The carrier write timeout and buffer budgets are core API options with defaults; they are not
  YAML keys, so existing profiles keep their meaning.
- The interop suite pins Xray 26.11.9. The framing has been stable, but a new Xray release needs a
  re-run of `tool/xray_interop.sh` before claiming compatibility.

### Performance

Measured on a Ryzen 5 7500F (linux/amd64, Go 1.27.2), `-benchmem -benchtime 500ms -count=3`, the
pre-hardening core profile (through `0048`) against the hardened tree. Absolute numbers are
microbenchmarks; the deltas are the relevant part:

| Benchmark | Before | After |
|---|---|---|
| encode 8 KiB Keep/Data | 551 ns, 1 alloc | 548 ns, 1 alloc |
| decode 8 KiB Keep/Data | 896 ns, 4 allocs | 910 ns, 4 allocs |
| carrier frame write, uncontended | 71–77 ns, 0 allocs | 92–105 ns, 0 allocs |
| carrier frame write, 30 s deadline | n/a | 122–135 ns, 0 allocs |
| pool dial + close | 1.46 µs, 21 allocs | 1.6–1.9 µs, 26 allocs |
| stream write 8 KiB | 678 ns, 0 allocs | 822–866 ns, 0 allocs |

The codec is unchanged. The per-frame write adds the deadline-aware turn (~25 ns); the per-session
path adds the bounded queue and the asynchronous End (~0.3 µs, five allocations per session, not
per byte). No hot path gained an allocation.

#### XHTTP packet-up

Packet-up keeps eight requests on the wire and a separate 24-seq response window: the write slot
is released at `WroteRequest`, while the response window stays gated, so `Write` does not wait for
an answer before starting the next request. HTTP/1.1 keeps the sequential shape; low-memory builds
keep the split but cap the post size, write slots and response window.

`tool/bench.sh` measures the public `xhttp.Client` over a fake transport with a fixed response
delay, 1 MiB per iteration and 64 KiB posts. It is a scheduler benchmark, not a network test; use
`tool/xray_interop.sh` for wire compatibility. One linux/amd64 run, `--benchtime 2x`:

| Response delay / request interval | stock mihomo | Rain Core |
|---|---:|---:|
| 30 ms / 1 ms | 2.09 MB/s | 30.20 MB/s |
| 150 ms / 1 ms | 0.43 MB/s | 6.76 MB/s |
| 30 ms / 30 ms | 1.09 MB/s | 2.17 MB/s |
| 150 ms / 30 ms | 0.36 MB/s | 1.93 MB/s |

At the default 30 ms interval the request interval is the ceiling, so the wider window does not
change throughput; the gain is for clients that lower `sc-min-posts-interval-ms` or operate above
about 240 ms RTT, where an eight-slot response-gated window would cap the uplink. Stock mihomo
still waits for every response. The Go microbenchmark `BenchmarkPacketUpUpload` in
`transport/xhttp` reaches the same conclusion with a fixed response transport (window 24 vs
window 8: about 3x at 30 ms and 150 ms). Numbers vary by about 20% between runs; the repository
records the method rather than a promise for a particular CPU.

### Memory

`core/0193` stops GEO verification from pinning the CN list and releases the
decoded domain slice once a matcher has been built. Measured with
[`core/cmd/mem_bench`](https://github.com/Hoxiee/RainClash/tree/dev/core/cmd/mem_bench)
on the app's 668-proxy profile (`GEOSITE,category-ru`, `GEOIP,RU`, one mrs
rule-provider), median of two runs:

| Profile | Before RSS | After RSS | Live heap before -> after |
|---|---:|---:|---:|
| real, 668 proxies | 75.9 MiB | 56.4 MiB (-25.7%) | 19.1 -> 4.6 MiB |
| `GEOSITE,cn` | 67.9 MiB | 51.0 MiB (-24.9%) | 16.8 -> 3.3 MiB |

Idle RSS per connection and connection rate stay within the loopback noise;
the patch changes cache lifetime, not the data path. The harness prints a
Markdown table per run and supports `-profile-only` for load-footprint
comparisons.

### RainClash layer

The former `feat: support ReClash` commit is grouped by product area:

| Patch | Concern |
|---|---|
| `rainclash/0010-adapter-integration` | external adapter registry, proxy metadata and dial hooks |
| `rainclash/0020-connection-observability` | flow evidence, connection progress and dial failure notifications |
| `rainclash/0030-traffic-policy` | policy hooks, site lock, direct split and UDP/443 rejection |
| `rainclash/0040-terminal-egress` | terminal egress ownership and resource domains |
| `rainclash/0041-dns-lifecycle` | DNS listener ownership, reload and shutdown |
| `rainclash/0050-provider-health` | health-check scheduling, ping loop and admission |
| `rainclash/0060-provider-fallback` | fallback mirrors, credentials and read budgets |
| `rainclash/0080-product-config` | geo digest, listener plumbing, controller log, ML-KEM, REALITY password, ping config, TrustTunnel QUIC, freedom metadata and WireGuard private config |

### Xray coverage

- **REALITY and TLS** — configurable global and per-proxy client version, adaptive
  X25519MLKEM768 policy with a per-server memo (modern-first, classic fallback), the Xray
  `password` alias, ML-DSA-65 verification, Xray fingerprint names, comma-separated certificate
  pins and name lists, ECH
  PEM/query forms, Chrome 155, Firefox 156/160, and Xray's
  current defaults: `chrome` = Chrome 155, `firefox` = Firefox 160; `chrome133` and `firefox148`
  keep the older mihomo parrots.
- **Share links** — `pqv` → `reality-opts.mldsa65-verify`, `vcn` → `name-cert-verify`,
  `?serverDescription=` after the remark, the full `fm` finalmask block for VLESS and Trojan
  (not just the fragment mask), Xray's `password` alias for the REALITY key, and Trojan REALITY
  links (`pbk`, `sid`, `pqv`). UDP masks are kept only for VLESS over XHTTP with `alpn: h3`.
  `core/0120` validates a pasted link before the Core sees it: REALITY needs a usable key and
  `sid`/`pqv` shape, REALITY parameters without `security=reality` are rejected instead of
  ignored, unsupported transports (quic/kcp) are skipped rather than dialed as TCP, and the
  SS, TUIC, VMess and HTTP/SOCKS fields map to the keys the outbounds actually read.
- **XHTTP** — default uplink data key, per-direction read/write deadlines, pipelined packet-up
  uploads with 8 write slots and a 24-seq response window, and the HTTP/2 flow governor
  (`h2-flow` / `h2-flow-control`). In `with_low_memory` builds the H3 receive windows and the
  packet-up post/in-flight budgets are capped with the other QUIC transports.
- **mux.cool** — VLESS Mux.Cool and XUDP client with carrier limits; a draining carrier
  closes without re-entering its own close.
- **protocol rules** — Xray's routing `protocol` matcher: `tls`, `http` and `quic` from the
  domain sniffers, `bittorrent` from TCP handshake, uTP and UDP tracker detection. The sniffer
  records the protocol before routing; the RainClash converter enables the sniffers a profile's
  rules need. `core/0131` classifies an HTTP request whose Host is an IP literal, and runs the
  protocol-only pass for a pure-IP destination when `override-destination` is off.
- **udp-443** — per-proxy and provider-override QUIC rejection.
- **providers** — `fallback-urls` for HTTP proxy and rule providers.
- **health checks** — `ping-config` with a destination check, sampling, and screen-aware scheduling.
- **XDRIVE** — VLESS over Google Drive, template storage or a local folder; the local service is
  disabled on Android.
- **finalmask** — Xray masks on VLESS and Trojan (`fragment`, `header-custom`, `sudoku`, `xmc`,
  `noise`, `udphop`, `xdns`, `xicmp`), plus the compact xdns spelling.
- **fragment** — `fragment-opts` on any proxy, including `dialer-proxy` hops.
- **relay buffers** — the bidirectional relay reads into a small (2 KiB) buffer while a
  plain stream is idle and grows to full pool buffers once data flows, so a TLS or REALITY
  connection waiting for its peer holds kilobytes instead of a 32 KiB pool buffer; a source
  with its own `ReadBuffer` (VMess chunks, for example) keeps full buffers because a frame
  can exceed the small one; low-memory builds keep the read-waiter path.
- **GEO database updates** — replacing the MMDB or ASN database closes the memory-mapped
  reader under an exclusive lock, so rule lookups wait for the new file instead of reading an
  unmapped buffer; concurrent GEO updates are skipped with `CompareAndSwap`.
- **GEO list lifetime** — verification no longer pins the CN matcher and its decoded domains,
  and a built geosite matcher releases the protobuf slice it was built from; a 668-proxy
  profile drops about 15 MB of live heap.
- **engine lifecycle** — a TUN stack whose start fails is torn down by the same close path,
  provider parser panics become load errors, TUIC stream accounting spans reconnects, and
  Hysteria2 Realm idle keep-alive connections close after 30 seconds.
- **low-memory builds** — with `-tags with_low_memory`, QUIC receive windows for Hysteria,
  Hysteria2, TUIC and ShadowQUIC are capped at 2 MiB per stream and 4 MiB per connection,
  the pool uses 16 KiB relay and 8 KiB UDP buffers, and the relay keeps its read-waiter path.
- **quality/security** — OpenVPN server identity, QUIC MTU discovery switch, TCP connect timeout,
  sniffer skip threshold, DNS serve-expired, gRPC frame reader hardening, share-link redaction,
  Snell `unsafe-raw` warning, graceful handling of unusable proxy options.

### Diagnostics

- Probe failures keep the upstream error text and log it, instead of a generic 503.
- `GET /proxies/{name}/transfer` reads a response body with a stall watchdog, so a tunnel that
  passes the header-only delay test but freezes after the first tens of kilobytes is visible.
  `ProxyTransfer` exposes the same test to in-process callers.

### Not in the series yet

Deliberately left out until they have a product reason and a tested integration:

- desync outbounds (ClashFest 0015–0022);
- proxy groups of type `chain` (ClashFest 0005);
- Prizrak's `smart` group, QUIC parrots, mKCP and the server-side roles of mux.cool, finalmask,
  XDRIVE and REALITY. XHTTP `h2-flow` and `h2-flow-control` are already in the series
  (`core/0073`).

They can be added as new layers without changing the base. The split `rainclash` layer also drops
the former fork's comment-only edit to `component/process/process.go`; it had no behavior.

## Verification

[`tool/rain_lab/`](https://github.com/Hoxiee/RainClash/tree/dev/tool/rain_lab) in the RainClash
repository is the reproducible lab for the import paths and the Xray surfaces. It generates
ephemeral keys and peer configs, starts stock Xray 26.11.9 and sing-box 1.13 peers, converts a
subscription corpus through the Dart importer, and drives every node through the Core's own
parse/apply/listener path. A node passes only when TCP returns `200 RAIN-ORIGIN-OK` and UDP returns
the echo payload.

```bash
SINGBOX_BIN=/path/to/sing-box python3 tool/rain_lab/run.py all
```

The corrected 26-node importer/live matrix is historical evidence from
2026-12-05, not a rerun of the current patch series. Each node also needs a
blocked-peer control that stops both transports. Historical external peer
observations relied on temporary fixtures that were not retained.

Current engine checks and open limits are summarized in [AUDIT.md](AUDIT.md);
[`tool/rain_lab/RESULTS.md`](https://github.com/Hoxiee/RainClash/blob/dev/tool/rain_lab/RESULTS.md)
separates them from historical importer results.
`tool/test.sh --profile NAME --build` includes transport race checks, nested
smux ownership regressions and the complete XHTTP inbound race matrix. Native
runtime and unresolved TLSMirror enrollment are not implied by green builds.

## Consuming from RainClash

RainClash keeps the two source trees beside the application module:

- `upstream/mihomo/` is the pristine mihomo submodule at `base.env`'s `MIHOMO_COMMIT`.
- `rain-core/` is this patch series.
- `core/mihomo/` is the generated, ignored checkout that the Go module builds. It is
  cloned from `upstream/mihomo` and patched by `tool/mihomo.dart apply` with the
  `rainclash` profile before every build.

`core/go.mod` keeps the replace to that generated tree:

```
replace github.com/metacubex/mihomo => ./mihomo
replace github.com/metacubex/smux => ./mihomo/third_party/smux
```

The smux replacement retains the pinned dependency's queued-write ownership
repair. Go ignores dependency-module replacements, so every consuming main
module must add it explicitly, adapting the relative path to its engine tree.

Do not apply the series to `upstream/mihomo`; the submodule stays clean, and the
build tool owns `core/mihomo`. The patched tree declares the module the REALITY
patch imports in its own `go.mod`:

```
require github.com/metacubex/mldsa v0.1.1
```

A host that replaces `github.com/metacubex/mihomo` with the patched tree inherits
that requirement; RainClash's host module also lists it explicitly.

The patch series is versioned independently. A host that consumes a release
should pin the `rain-core` gitlink, keep `base.env` and `upstream/mihomo` in
step, and let its own preparation step materialise the patched tree.

The FlClash adaptation exists because FlClash replaces upstream's `cmfa` build-tag constant with
`features.Android`; core keeps `features.CMFA`. If a host keeps `features.CMFA`, use the `core`
profile; the `flclash` layer performs the replacement.

## Adding a patch

- One component per patch, numbered in the layer directory. A patch carries the finished
  component, not the history of how it was fixed.
- Core patches go in `core/` and must apply before any host layer.
- Host patches go in `flclash/` or `rainclash/` and must apply after the profile they extend.
- Keep the original code credit. Patches ported from ClashFest/Prizrak/Veles/Citrus/Xray keep
  their comments and SPDX headers; add the source commit to the patch header.
- Ship a test when the change is logic rather than a constant.
- Record the condition under which the patch is deleted (upstream fix, feature removed, or the
  consuming app no longer needs it).
- Append the patch to the profile after the patches it depends on.
- Fix an existing component inside its patch. Add a patch only for a new component or an
  independently reviewable contract; a temporary security follow-up is folded into its component
  in the next batch and recorded in `consolidation.json`.

## When a patch stops applying

1. `tool/patch.sh apply <target> --profile <name>` names the first failing patch.
2. Try `git -C <target> apply --3way <patch>`. The patch files keep `index` lines, but a shallow
   consumer checkout may not have the preimage blobs; if `--3way` cannot run, use
   `git apply --reject` (or `patch -p1`) and resolve the `.rej` hunks by hand.
3. Commit the resolved state in a scratch branch that already has the earlier patches of the
   same profile.
4. Regenerate the patch as the diff of that commit against its parent:
   `git diff <parent> <commit> > patches/<layer>/<name>.patch`.
5. Re-run `tool/test.sh --profile <name>`.

A core bump that breaks several patches is a signal to check whether upstream fixed the problem
and the patch can be deleted.

## FAQ

### Is rain-core a separate proxy engine?

No. It is a patch series over upstream mihomo. RainClash ships the patched binary; the series is
public so the exact behaviour of that binary can be reviewed and rebuilt.

### How is it different from mihomo?

It adds the client-side Xray surface mihomo hosts need — VLESS REALITY with ML-DSA-65 and
ML-KEM, Vision, XHTTP, mux.cool, Xray share-link fields — plus diagnostics and the host hooks
RainClash uses for routing, health checks and connection evidence. Everything not listed as a
patch stays upstream.

### How quickly is a new mihomo release adopted?

A new upstream tag is normally rebased, tested and released within **1–3 days**; see
[Upstream tracking](#upstream-tracking). If a rebase is blocked, the previous base remains pinned
in `base.env` and a release is not claimed for the new tag.

### Can another client use it?

Yes. The `core` profile applies to a clean mihomo checkout and carries no RainClash references.
`flclash` adds the FlClash host contract; `rainclash` adds the application layers.

### How is the series verified?

`tool/test.sh` applies each profile to a fresh checkout at the pinned commit and runs the patched
packages. CI applies the full profile matrix, builds `core`, and runs `tool/xray_interop.sh`
against a pinned Xray-core release. `base.env` is the source of truth for the base a checkout
builds.

## Provenance and license

The series is GPL-3.0, like mihomo and RainClash. Xray compatibility patches are ported from
[ClashFest](https://github.com/Nemu-x/ClashFest); their code comments name the original ClashFest
patch, and several of them were originally adapted from
[Prizrak-Core](https://github.com/legiz-ru/Prizrak-Core), Rerowros/veles and getmikan/Citrus.
XDRIVE carries MPL-2.0 headers from Xray-core. Detailed credits are in [CREDITS.md](CREDITS.md).

The patches are provided as-is. They are not a claim that the resulting binary is identical to
stock mihomo: the host layers deliberately change lifecycle and can change the selected outbound.

## Composition audit

[AUDIT.md](AUDIT.md) records RC-001–RC-038, the additional lifecycle and Vision fixes, commands,
source pins and the remaining stock-peer/platform limits. [provenance.toml](provenance.toml)
records patch hashes, changed source files, the historical components of every consolidated patch
and the audited import revision; [consolidation.json](consolidation.json) keeps the source claims
and hashes of the 152 historical patches. Comparison snapshots are pinned separately; an
unrecorded historical donor revision remains unrecorded. Refresh patch metadata with `python3 tool/provenance.py --write` and check it
with `python3 tool/provenance.py --check`.

The same bounded probes can be run against a disposable patched tree, pristine mihomo and
Prizrak; results include explicit unsupported capabilities and expected donor failures:

```bash
python3 tool/compare.py --rain-target /tmp/patched-mihomo --out /tmp/core-comparison
```

XHTTP accepts writes into a bounded relay (32 KiB per direction) so deadlines can expire and be
cleared without destroying the HTTP session. A one-second graceful close reports incomplete
upload/HTTP-response errors and aborts outstanding requests; ambiguous uploads are never retried.
The public connection does not advertise half-close: packet-up has no independent FIN marker.
Finalmask UDP handshakes share one waiter per destination, have a ten-second upper bound, and
use cancellable waits. Captured variables stay scoped to their peer.
