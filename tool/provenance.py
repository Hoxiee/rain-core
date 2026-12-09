#!/usr/bin/env python3
"""Record patch bytes and source claims without inventing missing donor history."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess
import tomllib

ROOT = Path(__file__).resolve().parent.parent
AUDITED_REVISION = '97c6d3ee76c83b50ecf9795d7aad5d1b15acc30f'
SOURCES = [
    ('mihomo', 'MetaCubeX/mihomo', '0455d0d28c4526937380505153e65a843d8612e8'),
    ('prizrak', 'legiz-ru/Prizrak-Core', '2c12a6860d436fa150eaac74ca2a35b3f80cb5d9'),
    ('clashfest', 'Nemu-x/ClashFest', 'edf138eab56c7cf7475492cfc87707eae4796e68'),
    ('citrus', 'getmikan/Citrus', '648e4eb79b78069541f1381ebf746a0b82300ffb'),
    ('veles', 'Rerowros/veles', '02c91175365c94b1758649598413473132e27c6c'),
    ('xray', 'XTLS/Xray-core', '676eaf66f8f05d4d558ee7a74b4736623d3feeb9'),
]
FIXES = {
    'rainclash/0006-connection-progress.patch': ['rainclash/0030-rejected-tracker-progress.patch'],
    'rainclash/0005-flow-evidence.patch': ['rainclash/0029-flow-evidence-connected-leaf.patch'],
    'xray/0054-muxcool-protocol-hardening.patch': ['xray/0085-muxcool-truncated-frame-eof.patch'],
    'flclash/0001-flclash-host-integration.patch': ['flclash/0003-wait-for-rule-providers.patch'],
    'xray/0066-muxcool-carrier-lifecycle.patch': ['xray/0082-muxcool-shared-capacity-wakeup.patch'],
    'xray/0002-reality-adaptive-mlkem.patch': ['xray/0081-reality-bound-mlkem-memo.patch'],
    'xray/0041-finalmask.patch': ['xray/0074-finalmask-custom-lifecycle.patch', 'xray/0078-finalmask-packet-contracts.patch', 'xray/0080-vision-concurrent-classification.patch', 'xray/0084-udphop-unconnected-remote-only.patch', 'xray/0087-finalmask-noise-lifecycle.patch', 'xray/0118-vision-serverhello-reassembly.patch', 'xray/0120-vision-serverhello-records.patch'],
    'xray/0035-xhttp-conn-deadlines.patch': ['xray/0075-xhttp-io-lifecycle.patch', 'xray/0086-xhttp-server-abort-deadline.patch', 'xray/0091-xhttp-stream-request-drain.patch'],
    'xray/0038-xhttp-packet-up-pipelining.patch': ['xray/0075-xhttp-io-lifecycle.patch', 'xray/0083-xhttp-packet-up-ownership.patch', 'xray/0090-xhttp-session-queue-cancellation.patch'],
    'xray/0014-dns-serve-expired.patch': ['xray/0076-dns-stale-cancellation.patch', 'xray/0121-dns-request-scope.patch', 'xray/0122-dns-request-flags.patch'],
    'rainclash/0019-xhttp-session-bounds.patch': ['xray/0077-xhttp-session-validation.patch'],
    'rainclash/0004-provider-health-scheduling.patch': ['rainclash/0026-healthcheck-lifecycle.patch'],
    'rainclash/0018-ping-config.patch': ['rainclash/0026-healthcheck-lifecycle.patch'],
    'rainclash/0021-ping-loop-safety.patch': ['rainclash/0026-healthcheck-lifecycle.patch', 'rainclash/0028-healthcheck-release-idle-claims.patch', 'rainclash/0034-healthcheck-slot-suppression.patch'],
    'rainclash/0008-site-lock.patch': ['rainclash/0027-site-lock-inner-bypass.patch'],
    'xray/0003-vless-xdrive.patch': ['xray/0079-xdrive-worker-shutdown.patch', 'xray/0088-xdrive-close-drain.patch', 'xray/0092-xdrive-token-cancellation.patch', 'xray/0094-xdrive-stall-timer-lifecycle.patch', 'xray/0095-xdrive-template-token-cancellation.patch', 'xray/0096-xdrive-wal-conflicting-objects.patch', 'xray/0097-xdrive-local-read-limit.patch', 'xray/0098-xdrive-buffered-read-deadline.patch', 'xray/0099-xdrive-accept-after-close.patch', 'xray/0100-xdrive-drive-pagination-cycle.patch', 'xray/0101-xdrive-drive-id-cache-bound.patch', 'xray/0104-xdrive-local-root-isolation.patch', 'xray/0117-xdrive-close-contract.patch', 'xray/0119-xdrive-shutdown-bounds.patch'],
    'xray/0030-xdrive-muxcool-citrus-fixes.patch': ['xray/0079-xdrive-worker-shutdown.patch'],
    'rainclash/0025-terminal-egress.patch': ['rainclash/0032-egress-ownership.patch', 'rainclash/0033-dns-listener-owner.patch', 'rainclash/0035-dns-listener-lifetime.patch'],
    'rainclash/0015-fallback-urls.patch': ['rainclash/0036-fallback-urls-boundary.patch'],
    'rainclash/0034-healthcheck-slot-suppression.patch': ['rainclash/0037-healthcheck-admission.patch'],
}


def facts(path):
    data = path.read_bytes()
    text = data.decode()
    source = next((line.removeprefix('Source: ') for line in text.splitlines() if line.startswith('Source: ')), '')
    files = []
    for direction in ([], ['--reverse']):
        names = subprocess.run(['git', 'apply', '--numstat', '-z', *direction],
                               cwd=ROOT, input=data, capture_output=True, check=True).stdout
        files.extend(entry.split(b'\t', 2)[2].decode() for entry in names.split(b'\0') if entry)
    if not files:
        raise ValueError(f'{path}: no file changes in patch')
    return {'path': path.relative_to(ROOT / 'patches').as_posix(), 'sha256': hashlib.sha256(data).hexdigest(),
            'source_claim': source, 'files': list(dict.fromkeys(files))}


def write_manifest(path):
    previous = {p['path']: p for p in tomllib.loads(path.read_text()).get('patch', [])} if path.exists() else {}
    lines = ['format = 1', f'audited_series_commit = "{AUDITED_REVISION}"',
             'source_repository = "https://github.com/Hoxiee/rain-core"',
             'donor_history = "source claims may omit the historical donor revision; comparison snapshots do not fill that gap"', '']
    for name, repo, revision in SOURCES:
        lines += ['[[comparison_source]]', f'id = "{name}"', f'repository = "https://github.com/{repo}"', f'commit = "{revision}"', '']
    for patch in sorted((ROOT / 'patches').rglob('*.patch')):
        record = facts(patch)
        old = previous.get(record['path'], {})
        revision = old.get('imported_patch_revision', '')
        origin_hash = old.get('imported_patch_sha256', '')
        if not origin_hash:
            original = subprocess.run(['git', 'show', f'{AUDITED_REVISION}:patches/{record["path"]}'], cwd=ROOT, capture_output=True)
            if original.returncode == 0:
                revision = AUDITED_REVISION
                origin_hash = hashlib.sha256(original.stdout).hexdigest()
        record['imported_patch_revision'] = revision
        record['imported_patch_sha256'] = origin_hash
        record['own_fixes'] = FIXES.get(record['path'], [])
        lines += ['[[patch]]'] + [f'{key} = {json.dumps(value, ensure_ascii=False)}' for key, value in record.items()] + ['']
    path.write_text('\n'.join(lines))


def check_manifest(path):
    manifest = tomllib.loads(path.read_text())
    expected = {p.relative_to(ROOT / 'patches').as_posix(): facts(p) for p in (ROOT / 'patches').rglob('*.patch')}
    actual = {p['path']: p for p in manifest['patch']}
    if len(actual) != len(manifest['patch']) or set(actual) != set(expected):
        raise ValueError('patch inventory changed; run tool/provenance.py --write')
    for name, fact in expected.items():
        if any(actual[name].get(key) != value for key, value in fact.items()):
            raise ValueError(f'{name}: stale provenance; run tool/provenance.py --write')
        if actual[name].get('own_fixes') != FIXES.get(name, []):
            raise ValueError(f'{name}: stale hardening links')
        for fix in actual[name]['own_fixes']:
            if fix not in expected:
                raise ValueError(f'{name}: missing fix {fix}')
    for source in manifest['comparison_source']:
        if not re.fullmatch('[0-9a-f]{40}', source['commit']):
            raise ValueError(f'invalid comparison source: {source["id"]}')
    consolidation = ROOT / 'consolidation.json'
    if consolidation.exists():
        history = json.loads(consolidation.read_text())
        if history.get('format') != 1:
            raise ValueError('unsupported consolidation format')
        targets = set()
        for group in history['groups']:
            target = group['target']
            if target in targets or target not in expected:
                raise ValueError(f'invalid consolidation target: {target}')
            targets.add(target)
            if group['sha256'] != expected[target]['sha256']:
                raise ValueError(f'{target}: stale consolidation hash')
            components = group['components']
            if len(components) < 2 or components[0]['path'] != target:
                raise ValueError(f'{target}: invalid consolidation components')
            names = [component['path'] for component in components]
            if len(set(names)) != len(names) or any(name in expected for name in names[1:]):
                raise ValueError(f'{target}: duplicate or still active component')
            for component in components:
                if not re.fullmatch('[0-9a-f]{64}', component['sha256']):
                    raise ValueError(f'{target}: invalid component hash')
    print(f'provenance ok: {len(actual)} patches')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--write', action='store_true')
    parser.add_argument('--check', action='store_true')
    args = parser.parse_args()
    path = ROOT / 'provenance.toml'
    if args.write:
        write_manifest(path)
    check_manifest(path)


if __name__ == '__main__':
    main()
