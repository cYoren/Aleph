#!/usr/bin/env python3
"""Report live Aleph versions by platform. Never upload or submit anything."""
import json
from pathlib import Path
import re
import subprocess
import sys

APP = '6758858816'
PACKAGE = 'com.originalbible.original_bible'


def read(*args):
    return json.loads(subprocess.check_output(args, timeout=90))


def live_versions(apple, play):
    live = {'IOS': set(), 'MAC_OS': set(), 'ANDROID': set()}
    for item in apple['data']:
        attrs = item['attributes']
        if attrs['platform'] in ('IOS', 'MAC_OS') and attrs['appStoreState'] in (
            'READY_FOR_SALE', 'READY_FOR_DISTRIBUTION'
        ):
            live[attrs['platform']].add(attrs['versionString'])
    # Apple keeps historical versions marked READY_FOR_SALE after an update.
    for platform in ('IOS', 'MAC_OS'):
        if live[platform]:
            live[platform] = {max(live[platform], key=lambda v: tuple(map(int, v.split('.'))))}
    for track in play['tracks']['tracks']:
        if track['track'] == 'production':
            for release in track['releases'] or []:
                if release['status'] == 'completed':
                    live['ANDROID'].add(release['name'])
    return live


def main():
    source = (Path(__file__).resolve().parents[1] / 'pubspec.yaml').read_text()
    target = re.search(r'^version: ([\d.]+)\+', source, re.M)[1]
    apple = read('asc', 'versions', 'list', '--app', APP, '--paginate', '--output', 'json')
    play = read('gplay', 'status', '--package', PACKAGE)
    live = live_versions(apple, play)
    print(f'Target: {target}. Android uses the production release name; verify version codes separately.')
    for platform, versions in live.items():
        print(f'{platform}: {", ".join(sorted(versions)) or "no live release"}')
    return int(any(versions != {target} for versions in live.values()))


if __name__ == '__main__':
    sys.exit(main())
