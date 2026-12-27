"""Build the Linux download: dist/BugoutMux-Linux.tar.gz (no AI or books inside). Runs on any system.
   python tools/make-linux-app.py [output file]"""
import gzip, io, os, re, sys, tarfile
repo = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(repo, 'dist', 'BugoutMux-Linux.tar.gz')
pc = re.search(r"^\$appVersion = '([\d.]+)'", open(os.path.join(repo, 'mux', 'pc', 'bugout-mux.ps1'), encoding='utf-8').read(), re.M).group(1)
lx = re.search(r"^VERSION = '([\d.]+)'", open(os.path.join(repo, 'mux', 'linux', 'bugout-kit.py'), encoding='utf-8').read(), re.M).group(1)
if pc != lx:
    sys.exit('Versions differ: PC app %s, Linux app %s. Raise both.' % (pc, lx))
files = {}
for n in ('install.sh', 'uninstall.sh', 'READ ME.txt', 'drive.sh'):
    files['Mux/linux/' + n] = os.path.join(repo, 'mux', 'linux', n)
    if n != 'drive.sh':
        files[n] = files['Mux/linux/' + n]
for n in ('bugout-kit.py', 'mapcut.py', 'bugout-kit.svg'):
    files['Mux/' + n] = os.path.join(repo, 'mux', 'linux', n)
files['AI/webui/kb.md'] = os.path.join(repo, 'drive', 'AI', 'webui', 'kb.md')
# The Windows part as well: a Bugout drive made on Linux must also work on Windows. (Same files as mux/pc/make-app-zip.ps1.)
for f in os.listdir(os.path.join(repo, 'mux', 'pc')):
    if f.endswith('.ps1') and f != 'make-app-zip.ps1':
        files['Mux/' + f] = os.path.join(repo, 'mux', 'pc', f)
files['Mux/backup-drivers.ps1'] = os.path.join(repo, 'backup-drivers.ps1')
for src, to in (('mux/web', 'Mux/web/'), ('drive', 'Mux/template/drive/'), ('guide', 'Mux/template/guide/')):
    src = os.path.join(repo, src)
    for d, _, fs in os.walk(src):
        for f in fs:
            p = os.path.join(d, f); files[to + os.path.relpath(p, src).replace(os.sep, '/')] = p
os.makedirs(os.path.dirname(os.path.abspath(out)), exist_ok=True)
with open(out, 'wb') as raw, gzip.GzipFile('', 'wb', 9, raw, 0) as g, tarfile.open(fileobj=g, mode='w', format=tarfile.PAX_FORMAT) as t:
    for n in sorted(files):
        b = open(files[n], 'rb').read()
        if n.endswith(('.sh', '.py')) and b'\r' in b:
            sys.exit(n + ' has Windows line endings: Linux would not run it.')
        i = tarfile.TarInfo('bugout-kit/' + n); i.size = len(b); i.mode = 0o755 if n.endswith(('.sh', 'bugout-kit.py')) else 0o644; t.addfile(i, io.BytesIO(b))
print('%s  %s  %d files  %.1f MB' % (out, lx, len(files), os.path.getsize(out) / 1e6))
