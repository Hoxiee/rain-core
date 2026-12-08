#!/usr/bin/env python3
"""Run identical bounded contract probes on pinned, disposable source trees."""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import tomllib

ROOT = Path(__file__).resolve().parent.parent
PINS = {
    source['id']: (source['repository'] + '.git', source['commit'])
    for source in tomllib.loads((ROOT / 'provenance.toml').read_text())['comparison_source']
    if source['id'] in ('mihomo', 'prizrak')
}


def run(argv, **kwargs):
    return subprocess.run(argv, check=True, text=True, **kwargs)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--out', type=Path, required=True)
    parser.add_argument('--rain-target', type=Path, required=True, help='disposable, already patched source tree')
    parser.add_argument('--mihomo-cache', type=Path)
    parser.add_argument('--prizrak-cache', type=Path)
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    summary = {}
    with tempfile.TemporaryDirectory(prefix='rain-core-compare-') as scratch:
        for name in ['rain', 'mihomo', 'prizrak']:
            target = args.rain_target.resolve() if name == 'rain' else Path(scratch) / name
            if name != 'rain':
                url, revision = PINS[name]
                cache = getattr(args, f'{name}_cache')
                if cache:
                    run(['git', 'clone', '--quiet', '--shared', str(cache.resolve()), str(target)])
                else:
                    run(['git', 'init', '--quiet', str(target)])
                    run(['git', '-C', str(target), 'fetch', '--quiet', '--depth=1', url, revision])
                run(['git', '-C', str(target), 'checkout', '--quiet', revision])
                actual = subprocess.check_output(['git', '-C', str(target), 'rev-parse', 'HEAD'], text=True).strip()
                if actual != revision:
                    raise RuntimeError(f'{name}: unexpected source {actual}')
            packages = []
            probes = []
            try:
                for package, fixture in [('transport/xhttp', 'xhttp_test.go'), ('transport/finalmask/custom', 'custom_test.go')]:
                    if not (target / package).is_dir():
                        continue
                    probe = target / package / 'rain_audit_probe_test.go'
                    if probe.exists():
                        raise RuntimeError(f'probe collision: {probe}')
                    shutil.copyfile(ROOT / 'tool/probes' / fixture, probe)
                    probes.append(probe)
                    packages.append(f'./{package}')
                proc = subprocess.run(['go', 'test', '-json', '-count=1', '-run', '^TestAuditProbe', '-timeout', '30s', *packages],
                                      cwd=target, text=True, capture_output=True, env=os.environ | {'GOFLAGS': '-mod=mod'})
                (args.out / f'{name}.jsonl').write_text(proc.stdout)
                (args.out / f'{name}.stderr').write_text(proc.stderr)
                tests = {}
                for line in proc.stdout.splitlines():
                    event = json.loads(line)
                    if event.get('Test') and event['Action'] in ('pass', 'fail', 'skip'):
                        tests[event['Package'] + '/' + event['Test']] = event['Action']
                expected = {f'github.com/metacubex/mihomo/{package[2:]}' for package in packages}
                observed = {key.rsplit('/', 1)[0] for key in tests}
                if observed != expected:
                    raise RuntimeError(f'{name}: probe packages did not run: {expected - observed}; {proc.stderr}')
                if proc.returncode and 'fail' not in tests.values():
                    raise RuntimeError(f'{name}: failure outside a probe: {proc.stderr}')
                summary[name] = {'exit_code': proc.returncode, 'tests': tests,
                                 'source': 'working-tree' if name == 'rain' else PINS[name][1],
                                 'finalmask': 'available' if any('/custom/' in key for key in tests) else 'absent'}
            finally:
                for probe in probes:
                    probe.unlink()
    (args.out / 'summary.json').write_text(json.dumps(summary, indent=2) + '\n')
    print(json.dumps(summary, indent=2))
    if summary['rain']['exit_code']:
        raise SystemExit(1)


if __name__ == '__main__':
    main()
