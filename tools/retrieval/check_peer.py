"""Read-only coordination check. Output is local and may contain private metadata."""
import argparse
import json
from pathlib import Path
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
TOPICS = re.compile(r'retriev|embed|search|rank|memory|offline|evidence|indexing|consolidat|semantic|vector|git.pilot|private chat', re.I)


def read(*args):
    return subprocess.run(args, check=True, capture_output=True, text=True,
                          encoding='utf8', errors='replace', timeout=20).stdout.strip()


def inspect(path, offline):
    print('Local checkout:', path)
    if not (path/'.git').exists():
        print('Missing checkout. Review with an authorized GitHub connection.')
        return False
    def git(*args):
        return read('git', '-C', str(path), *args)
    print(git('log', '-1', '--format=%h %cs %s'))
    print(git('log', '-4', '--all', '--format=%h %cs %s', '--',
              'docs/RETRIEVAL_RESEARCH.md', 'docs/RETRIEVAL_ROADMAP.md',
              'tools/retrieval', 'workers/pod-assistant/git-*.js',
              'workers/pod-assistant/memory.js', 'mux/web/index.html',
              ':(glob)**/LocalLookup.kt'))
    if offline:
        return False
    origin = git('remote', 'get-url', 'origin')
    match = re.fullmatch(r'(?:https://github[.]com/|git@github[.]com:)([\w.-]+/[\w.-]+?)(?:[.]git)?/?', origin)
    if not match:
        print('No GitHub origin. Check the upstream project separately.')
        return False
    repo = match.group(1)
    def api(endpoint):
        return json.loads(read('gh', 'api', '--hostname', 'github.com', 'repos/'+repo+'/'+endpoint))
    for rev in ('main', 'codex/retrieval-coordination'):
        commit = api('commits/'+rev)
        print(rev, commit['sha'][:12], commit['commit']['message'].splitlines()[0])
    recent = api('commits?per_page=30')
    for item in recent:
        title = item['commit']['message'].splitlines()[0]
        if TOPICS.search(title):
            print('Recent:', item['sha'][:12], title)
    prs = api('pulls?state=open&per_page=100')
    for pr in prs:
        if TOPICS.search(pr['title']+' '+pr['head']['ref']):
            print('Open PR', pr['number'], pr['head']['sha'][:12], pr['title'])
    if len(prs) == 100:
        print('More pull requests may exist. Review remaining pages.')
        return False
    return True


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('peer', type=Path, help='authorized sibling checkout')
    parser.add_argument('--offline', action='store_true')
    args = parser.parse_args()
    current = True
    for path in (ROOT, args.peer.resolve()):
        try:
            current = inspect(path, args.offline) and current
        except (OSError, subprocess.SubprocessError, ValueError, KeyError):
            print('Check incomplete. Verify Git, gh access and the research branch.')
            current = False
    print('Read both logs and inspect relevant diffs. Do not publish raw output.')
    if not current:
        print('STALE or partial. Verify online before claiming a fresh review.')
        sys.exit(2)
