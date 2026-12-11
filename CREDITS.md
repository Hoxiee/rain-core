# Credits

This repository is a patch series, not an independent proxy implementation. The code in the
patches comes from the projects below; the original comments, SPDX headers and patch numbers are
kept wherever the source had them.

## Base

- [MetaCubeX/mihomo](https://github.com/MetaCubeX/mihomo) — GPL-3.0. The upstream tree the series
  applies to (tag `v1.19.34`).

## FlClash and RainClash layers

- [Hoxiee/mihomo](https://github.com/Hoxiee/mihomo), branch `ReClash` — GPL-3.0. FlClash host
  integration (`797b6757`) is kept as one patch in `flclash/`; the RainClash additions of
  `5635c762` are split into the `rainclash/` layer by concern.
- [chen08209/FlClash](https://github.com/chen08209/FlClash) — GPL-3.0. The host integration this
  layer descends from.

## Xray compatibility layer

- [Nemu-x/ClashFest](https://github.com/Nemu-x/ClashFest) — GPL-3.0. The patch series this layer is
  ported from. Each patch header names its ClashFest number; the code comments keep the same
  references.
- [legiz-ru/Prizrak-Core](https://github.com/legiz-ru/Prizrak-Core) — GPL-3.0. Origin of the
  finalmask implementation, the compact xdns spelling, Firefox 156/160 fingerprints, the mux.cool
  client, XDRIVE, the modern-first REALITY hello policy, the XHTTP HTTP/2 flow governor in
  `core/0073`, and the freedom outbound with its per-outbound sockopt and TLS-fragment transport.
- [Medium1992/mihomo-proxy-ros](https://github.com/Medium1992/mihomo-proxy-ros) — GPL-3.0. XHTTP
  dial coalescing in `core/0073`.
- [Rerowros/veles](https://github.com/Rerowros/veles) — GPL-3.0. Source of the graceful proxy
  options, Chrome 155, XHTTP packet-up work, several REALITY fixes as adapted by ClashFest, the
  packet-up write-slot/response-window split and low-memory XHTTP bounds in `core/0072`, and the
  low-memory QUIC window policy in `core/0192`.
- [getmikan/Citrus](https://github.com/getmikan/Citrus) — GPL-3.0. Origin of the chain/REALITY
  ideas, the XDRIVE/Mux.Cool code that ClashFest adapted, the adaptive relay copy in
  `core/0170` (via Rerowros/veles), the MMDB lifetime fix in `core/0180`, and the
  FakeIP pool locking in `core/0190`, the OpenVPN datagram buffer fix in `core/0113`, and the
  TUN, provider, TUIC and Hysteria2 Realm lifecycle fixes in `core/0191`.
- [Nemu-x/SlothClash](https://github.com/Nemu-x/SlothClash) — GPL-3.0. Origin of the desync patch
  family (not included) and of the transfer diagnostics (ClashFest 0024–0025) included here.
- [XTLS/Xray-core](https://github.com/XTLS/Xray-core) — MPL-2.0. The XDRIVE transport files carry
  their original MPL-2.0 headers; keep them when redistributing. Its `protocol` routing matcher,
  `common/protocol/bittorrent` detector and `proxy/freedom` fragment/stream settings define the
  behavior of `core/0130`–`0131` and `core/0111`.
- [SagerNet/sing-box](https://github.com/SagerNet/sing-box) — GPL-3.0. The BitTorrent uTP and UDP
  tracker detection in `core/0130` is ported from `common/sniff/bittorrent.go` (commit `df1b8e62`);
  the server-name splitting and ACK wait of `core/0111` follow `common/tlsfragment`.

## Core diagnostics

- [Nemu-x/ClashFest](https://github.com/Nemu-x/ClashFest) — GPL-3.0. Probe error details
  (ClashFest 0016) and the transfer test (ClashFest 0024–0025), with the router hunk adapted to
  RainClash's endpoint set.

## Libraries referenced by the patches

- [metacubex/smux](https://github.com/metacubex/smux) — MIT. Patch `core/0061`
  carries a minimal local copy of revision `d0c8756d3141` with its license,
  fixes queued-write payload ownership and adds deterministic regression tests.
- [metacubex/utls](https://github.com/metacubex/utls) — BSD-3-Clause. The TLS fingerprint
  implementation the patches extend without forking.
- [metacubex/mldsa](https://github.com/metacubex/mldsa) — BSD-3-Clause. The ML-DSA-65
  verification used by the REALITY patch.

## RainClash

- [Hoxiee/RainClash](https://github.com/Hoxiee/RainClash) — GPL-3.0. The application that consumes
  this series and the source of the host-integration requirements. `core/0030` sets the
  current-browser fingerprint defaults, and `core/0120` completes the Xray share-link conversion
  over the Prizrak converter and the ClashFest finalmask port.

If a patch file and this summary disagree, the patch header and the source file's SPDX header are
authoritative.

## Composition hardening

Rain-core's RC audit is carried separately from the donor ports: `core/0050`,
`core/0061`, `core/0071`, `core/0081`, `core/0090`–`0091`, `core/0100`, `core/0113`,
`core/0120`, `core/0170`, `core/0180`, `core/0190`–`0192` and `rainclash/0020`,
`rainclash/0040`–`0041`, `rainclash/0050` and `rainclash/0080`. These patches repair Finalmask
lifecycle/deadlines, XHTTP I/O and session validation, DNS cancellation and request scope,
provider ownership, internal Site Lock routing, XDRIVE worker joins and close bounds, and
mihomo Vision classification across TCP reads and TLS records. The DNS ECS cache key follows Citrus at `648e4eb7`; the donor
source claims and exact patch hashes remain in `provenance.toml`, and missing historical donor
revisions are explicitly identified there.
