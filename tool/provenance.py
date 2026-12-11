#!/usr/bin/env python3
"""Record patch bytes and source claims without inventing missing donor history."""
import argparse
import hashlib
import collections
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
FIXES = {}

# A patch moved between layers keeps the provenance of its old path.
RENAMED = {
    'core/0073-xhttp-extensions.patch': 'rainclash/0070-xhttp-extensions.patch',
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


def consolidated_from():
    consolidation = ROOT / 'consolidation.json'
    if not consolidation.exists():
        return {}
    history = json.loads(consolidation.read_text())
    return {group['target']: [component['path'] for component in group['components'][1:]]
            for group in history['groups']}


def historical_facts(tag, name):
    data = subprocess.run(['git', 'show', f'{tag}:patches/{name}'], cwd=ROOT, capture_output=True)
    if data.returncode != 0:
        raise ValueError(f'{name}: not in {tag}; fetch the tag with `git fetch --tags`')
    names = subprocess.run(['git', 'apply', '--numstat', '-z'], cwd=ROOT, input=data.stdout,
                           capture_output=True, check=True).stdout
    files = [entry.split(b'\t', 2)[2].decode() for entry in names.split(b'\0') if entry]
    return hashlib.sha256(data.stdout).hexdigest(), files


def write_manifest(path):
    previous = {p['path']: p for p in tomllib.loads(path.read_text()).get('patch', [])} if path.exists() else {}
    components = consolidated_from()
    lines = ['format = 1', f'audited_series_commit = "{AUDITED_REVISION}"',
             'source_repository = "https://github.com/Hoxiee/rain-core"',
             'donor_history = "source claims may omit the historical donor revision; comparison snapshots do not fill that gap"', '']
    for name, repo, revision in SOURCES:
        lines += ['[[comparison_source]]', f'id = "{name}"', f'repository = "https://github.com/{repo}"', f'commit = "{revision}"', '']
    for patch in sorted((ROOT / 'patches').rglob('*.patch')):
        record = facts(patch)
        origin_path = RENAMED.get(record['path'], record['path'])
        old = previous.get(record['path'], previous.get(origin_path, {}))
        revision = old.get('imported_patch_revision', '')
        origin_hash = old.get('imported_patch_sha256', '')
        if not origin_hash:
            original = subprocess.run(['git', 'show', f'{AUDITED_REVISION}:patches/{origin_path}'], cwd=ROOT, capture_output=True)
            if original.returncode == 0:
                revision = AUDITED_REVISION
                origin_hash = hashlib.sha256(original.stdout).hexdigest()
        record['imported_patch_revision'] = revision
        record['imported_patch_sha256'] = origin_hash
        record['own_fixes'] = FIXES.get(record['path'], [])
        record['consolidated_from'] = components.get(record['path'], [])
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
    links = consolidated_from()
    for name in expected:
        if actual[name].get('consolidated_from', []) != links.get(name, []):
            raise ValueError(f'{name}: stale consolidation link')
    consolidation = ROOT / 'consolidation.json'
    if consolidation.exists():
        history = json.loads(consolidation.read_text())
        if history.get('format') != 1:
            raise ValueError('unsupported consolidation format')
        tag = history.get('historical_tag', '')
        declared = history.get('split_components', {})
        targets = set()
        for group in history['groups']:
            target = group['target']
            if target in targets or target not in expected:
                raise ValueError(f'invalid consolidation target: {target}')
            targets.add(target)
            if group['sha256'] != expected[target]['sha256']:
                raise ValueError(f'{target}: stale consolidation hash')
            group_components = group['components']
            if len(group_components) < 2 or group_components[0]['path'] != target:
                raise ValueError(f'{target}: invalid consolidation components')
            names = [component['path'] for component in group_components]
            if len(set(names)) != len(names) or any(name in expected for name in names[1:]):
                raise ValueError(f'{target}: duplicate or still active component')
            for component in group_components:
                if not re.fullmatch('[0-9a-f]{64}', component['sha256']):
                    raise ValueError(f'{target}: invalid component hash')
        historical = [component['path'] for group in history['groups']
                      for component in group['components'][1:]]
        counts = collections.Counter(historical)
        if len(counts) != history.get('historical_patches'):
            raise ValueError(f'historical patch count: {len(counts)} != {history.get("historical_patches")}')
        for name, count in counts.items():
            if count != len(declared.get(name, [name])):
                raise ValueError(f'{name}: {count} component references, expected {len(declared.get(name, [name]))}')
        for name, split_targets in declared.items():
            if name not in counts:
                raise ValueError(f'{name}: split component is unused')
            listed = sorted(group['target'] for group in history['groups']
                            if any(component['path'] == name for component in group['components'][1:]))
            if listed != sorted(split_targets):
                raise ValueError(f'{name}: split targets {listed} != {split_targets}')
        if not tag:
            raise ValueError('missing historical_tag')
        for group in history['groups']:
            for component in group['components'][1:]:
                digest, files = historical_facts(tag, component['path'])
                if digest != component['sha256']:
                    raise ValueError(f'{component["path"]}: historical hash mismatch')
                if files != component['files']:
                    raise ValueError(f'{component["path"]}: historical file list mismatch')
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
