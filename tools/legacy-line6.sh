#!/bin/sh
# Reversible, local-only retirement of the three inventoried official components.
set -eu
exec /usr/bin/python3 - "$@" <<'PY'
import datetime, hashlib, json, os, pathlib, stat, subprocess, sys, tempfile

COMPONENTS = (
    pathlib.Path('/Library/Extensions/Line6AudioUniversal.kext'),
    pathlib.Path('/Library/Audio/MIDI Drivers/Line6MIDIUniversal.plugin'),
    pathlib.Path('/Library/PreferencePanes/Line6AudioMIDI.prefPane'),
)
RECEIPTS = ('com.line6.driver.toneport.pkg', 'com.line6.driver.midi.pkg',
            'com.line6.application.l6audiomidiprefpane.package')
ROOT_STORE = pathlib.Path('/Library/Application Support/TonePort Revival/Legacy Backup')

def die(message):
    raise SystemExit(message)

def run(*args):
    subprocess.run(args, check=True)

def digest(path):
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        for block in iter(lambda: f.read(1024 * 1024), b''):
            h.update(block)
    return h.hexdigest()

def manifest(root):
    result = {}
    entries = [root] + sorted(root.rglob('*')) if root.is_dir() else [root]
    for path in entries:
        st = path.lstat()
        entry = {'mode': stat.S_IMODE(st.st_mode), 'uid': st.st_uid, 'gid': st.st_gid,
                 'flags': st.st_flags, 'mtime_ns': st.st_mtime_ns}
        if stat.S_ISREG(st.st_mode):
            entry.update(type='file', sha256=digest(path), size=st.st_size)
        elif stat.S_ISDIR(st.st_mode):
            entry['type'] = 'directory'
        elif stat.S_ISLNK(st.st_mode):
            entry.update(type='symlink', target=os.readlink(path))
        else:
            die('Unsupported filesystem object: ' + str(path))
        names = subprocess.run(['/usr/bin/xattr', '-s', str(path)], check=True, capture_output=True, text=True).stdout.splitlines()
        entry['xattrs'] = {}
        for name in sorted(names):
            value = subprocess.run(['/usr/bin/xattr', '-s', '-px', name, str(path)], check=True, capture_output=True, text=True).stdout
            entry['xattrs'][name] = ''.join(value.split()).lower()
        result[str(path.relative_to(root))] = entry
    return result

def equivalent(expected, actual):
    # CPIO keeps original ownership metadata; an unprivileged extraction belongs
    # to the extracting user. Nanosecond mtimes are not portable in CPIO.
    fields = ('type', 'mode', 'sha256', 'size', 'target')
    return expected.keys() == actual.keys() and all(
        all(expected[key].get(field) == actual[key].get(field) for field in fields)
        and all(actual[key]['xattrs'].get(name) == value for name, value in expected[key]['xattrs'].items())
        # macOS may add its provenance attribute to newly created extracted files.
        and set(actual[key]['xattrs']) - set(expected[key]['xattrs']) <= {'com.apple.provenance'}
        for key in expected)

def archive_component(source, destination):
    before = manifest(source)
    run('/usr/bin/ditto', '-c', '-z', '--keepParent', '--rsrc', '--extattr', '--acl', str(source), str(destination))
    with tempfile.TemporaryDirectory(prefix='verify-', dir=destination.parent) as tmp:
        run('/usr/bin/ditto', '-x', '-z', '--rsrc', '--extattr', '--acl', str(destination), tmp)
        restored = pathlib.Path(tmp) / source.name
        if not equivalent(before, manifest(restored)):
            die('Archive verification failed: ' + str(source))
    if manifest(source) != before:
        die('Source changed during backup; nothing was removed: ' + str(source))
    return before

def backup_to(destination):
    destination.mkdir(mode=0o700)
    records = {'format': 1, 'created': datetime.datetime.now(datetime.timezone.utc).isoformat(), 'components': {}}
    for source in COMPONENTS:
        if source.is_symlink() or not source.is_dir():
            die('Expected original component missing or symlink: ' + str(source))
        archive = destination / (source.name + '.cpio.gz')
        entries = archive_component(source, archive)
        records['components'][str(source)] = {'archive': archive.name, 'archive_sha256': digest(archive), 'entries': entries}
    receipts = destination / 'receipts'
    receipts.mkdir(mode=0o700)
    for receipt in RECEIPTS:
        for suffix in ('.bom', '.plist'):
            source = pathlib.Path('/var/db/receipts') / (receipt + suffix)
            if source.is_file() and not source.is_symlink():
                run('/usr/bin/ditto', '--rsrc', '--extattr', '--acl', str(source), str(receipts / source.name))
        data = subprocess.run(['/usr/sbin/pkgutil', '--pkg-info-plist', receipt], check=True, capture_output=True).stdout
        (receipts / (receipt + '.pkg-info.plist')).write_bytes(data)
    records['receipt_files'] = {p.name: digest(p) for p in receipts.iterdir()}
    (destination / 'manifest.json').write_text(json.dumps(records, indent=2) + '\n')
    print('Verified backup:', destination, flush=True)
    return records

def secure_ancestors(path):
    for p in reversed((path, *path.parents)):
        if not p.exists():
            continue
        st = p.lstat()
        if not stat.S_ISDIR(st.st_mode) or st.st_uid != 0 or st.st_mode & 0o022:
            die('Unsafe administrative backup directory: ' + str(p))

def require_root():
    if os.geteuid() != 0:
        die('This operation requires administrator rights. Run this exact script with sudo.')

mode = sys.argv[1] if len(sys.argv) == 2 else ''
if mode == '--status' or mode == '--dry-run':
    for source in COMPONENTS:
        print(('INSTALLED ' if source.exists() else 'ABSENT    ') + str(source))
    print('Administrative backup:', ROOT_STORE, '(present)' if ROOT_STORE.exists() else '(not created)')
    if mode == '--dry-run':
        print('Removal will first archive and verify all three components, then move them to Originals under that backup.')
        print('No files changed. No unload, reboot, receipt removal, or security setting changes.')
elif mode == '--backup':
    if os.geteuid() == 0:
        die('Run --backup as your normal user; --remove independently creates a root-owned backup.')
    parent = pathlib.Path.home() / 'toneport-revival-local-backups'
    if parent.is_symlink():
        die('Backup parent must not be a symlink.')
    parent.mkdir(mode=0o700, exist_ok=True)
    st = parent.stat()
    if st.st_uid != os.geteuid() or st.st_mode & 0o077:
        die('Backup parent must belong to you with mode 700.')
    name = 'line6-official-' + datetime.datetime.now().strftime('%Y%m%d-%H%M%S')
    backup_to(parent / name)
elif mode == '--remove':
    require_root()
    secure_ancestors(ROOT_STORE.parent)
    if not ROOT_STORE.parent.exists():
        die('Install TonePort Revival first so its support directory exists.')
    if ROOT_STORE.exists() or ROOT_STORE.is_symlink():
        die('Administrative backup already exists. Use --status or --restore; it will never be overwritten.')
    records = backup_to(ROOT_STORE)
    originals = ROOT_STORE / 'Originals'
    originals.mkdir(mode=0o700)
    # Re-check all sources before the first move. No recursively broad deletion.
    for source in COMPONENTS:
        if manifest(source) != records['components'][str(source)]['entries']:
            die('Source changed after backup; nothing was removed: ' + str(source))
    for source in COMPONENTS:
        source.rename(originals / source.name)
        print('Retired:', source, flush=True)
    print('Official files are no longer in their active locations. Reboot macOS to finish unloading any cached driver.')
    print('Receipts are retained for restoration. No security settings changed. Original files and verified archives retained at:', ROOT_STORE)
elif mode == '--restore':
    require_root()
    secure_ancestors(ROOT_STORE)
    if not ROOT_STORE.is_dir():
        die('No administrative backup to restore.')
    records = json.loads((ROOT_STORE / 'manifest.json').read_text())
    originals = ROOT_STORE / 'Originals'
    # Fixed allowlist only: manifest content can never choose a target path.
    pending = []
    for target in COMPONENTS:
        source = originals / target.name
        if not source.exists():
            if target.exists():
                print('Already present (left unchanged):', target)
                continue
            die('Original is missing. Archives remain available for manual recovery: ' + str(target))
        if target.exists() or target.is_symlink():
            die('Refusing to overwrite an installed component: ' + str(target))
        expected = records['components'][str(target)]['entries']
        if manifest(source) != expected:
            die('Original changed in backup; refusing automatic restore: ' + str(source))
        secure_ancestors(target.parent)
        pending.append((source, target))
    for source, target in pending:
        source.rename(target)
        print('Restored:', target, flush=True)
    print('Reboot macOS before using the original Line 6 driver. Archives are retained.')
else:
    die('Usage: legacy-line6.sh --status | --dry-run | --backup | --remove | --restore')
PY
