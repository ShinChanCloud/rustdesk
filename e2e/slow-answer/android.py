#!/usr/bin/env python3
"""What an Android device shows as its status when its rendezvous server answers every registration late.

  android.py <before apk> <after apk> <hbbs> <out dir> [<delay ms> ...]

Runs beside an emulator on an ubuntu runner. The server is rustdesk-server's hbbs on the runner
(10.0.2.2 from the emulator); a relay in front of it (udpdelay.py) holds its answers back. Each
build is installed fresh and its service started twice: straight at the server, then through the
relay. The status is the last line of the "Share screen" card.

Screenshots and UI dumps show the device's ID and go to <out dir>-raw, which the workflow encrypts.
"""
import os, re, shutil, subprocess, sys, time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from ui import center, label, nodes

BEFORE, AFTER, HBBS, OUT = [os.path.abspath(a) for a in sys.argv[1:5]]
DELAYS = [int(a) for a in sys.argv[5:]] or [1200]
RAW = OUT + '-raw'
WORK = OUT + '-work'
PKG = 'com.carriez.flutter_hbb'
DATA = '/data/user/0/%s/app_flutter' % PKG
SRV, FRONT = 31116, 32116
WAIT = int(os.environ.get('WAIT', '75'))
for d in (OUT, RAW, WORK):
    os.makedirs(d, exist_ok=True)
T0 = time.time()
FAILS = []
MYID = ''
STEP = 0
STATUS = ('Ready', 'Connecting to the RustDesk network...', 'Not ready. Please check your connection')


def scrub(text):
    for secret in (MYID, ' '.join(re.findall('...?', MYID)) if MYID else ''):
        if secret:
            text = text.replace(secret, '<id>')
    return text


def log(msg):
    line = scrub('%7.1f %s' % (time.time() - T0, msg))
    print(line, flush=True)
    with open(os.path.join(OUT, 'timeline.txt'), 'a') as f:
        f.write(line + '\n')


def check(name, ok, detail=''):
    log('%s %s%s' % ('PASS' if ok else 'FAIL', name, ' - ' + detail if detail else ''))
    if not ok:
        FAILS.append(name)


def adb(*args, timeout=120):
    try:
        return subprocess.run(('adb',) + args, capture_output=True, text=True, errors='replace', timeout=timeout).stdout
    except subprocess.TimeoutExpired:
        return ''


def sh(cmd, timeout=120):
    return adb('shell', cmd, timeout=timeout)


def dump():
    xml = os.path.join(RAW, 'cur.xml')
    for _ in range(3):
        if os.path.exists(xml):
            os.remove(xml)
        sh('uiautomator dump /sdcard/ui.xml', timeout=40)
        adb('pull', '/sdcard/ui.xml', xml, timeout=40)
        try:
            return nodes(xml)
        except Exception:
            time.sleep(1)
    return []


def keep(ns, tag):
    global STEP
    STEP += 1
    base = os.path.join(RAW, '%02d-%s' % (STEP, tag))
    with open(base + '.txt', 'w') as f:
        for n in ns:
            f.write('%s click=%d en=%d %s "%s"\n' % (n['b'], n['click'], n['enabled'], n['cls'].split('.')[-1], label(n)))
    with open(base + '.png', 'wb') as f:
        f.write(subprocess.run(['adb', 'exec-out', 'screencap', '-p'], capture_output=True, timeout=60).stdout)


def find(ns, rx, lowest=False):
    hits = [n for n in ns if n['enabled'] and re.search(rx, label(n))]
    if not hits:
        return None
    return center(max(hits, key=lambda n: n['b'][1]) if lowest else hits[0])


def tap(xy):
    sh('input tap %d %d' % xy)


# What a first start of the service asks, in the order to answer when several show. A capture
# request offers "A single app" first; "Start" is there only once "Entire screen" is chosen.
ANSWERS = [r'^I Agree$', r'^Choose folder$', r'^USE THIS FOLDER$', r'^(ALLOW|Allow)$', r'^Skip$', r'^(Start now|Start)$',
           r'^Entire screen$', r'^A single app$', r'^(OK|Ok)$', r'^(Wait|Got it|Accept|Continue|While using the app)$']


def start_service(tag):
    sh('monkey -p %s -c android.intent.category.LAUNCHER 1' % PKG)
    time.sleep(12)
    end = time.time() + 240
    running = 0
    while time.time() < end:
        ns = dump()
        labels = [label(n) for n in ns]
        if any("Launcher isn't responding" in l for l in labels) and find(ns, r'^Close app$'):
            log('  %s: closing the launcher, which is not responding' % tag)
            tap(find(ns, r'^Close app$'))
            time.sleep(8)
            continue
        on = any(re.search(r'^Stop service$', l) for l in labels)
        hit = next((rx for rx in ANSWERS if find(ns, rx)), None)
        if on and not hit:
            running += 1
            if running >= 2:
                return True
            time.sleep(2)
            continue
        if hit:
            log('  %s: answering "%s"' % (tag, [l for l in labels if re.search(hit, l)][0]))
            tap(find(ns, hit))
        elif find(ns, r'^Start service$'):
            log('  %s: Start service' % tag)
            tap(find(ns, r'^Start service$'))
        elif find(ns, r'^Share screen', lowest=True):
            tap(find(ns, r'^Share screen', lowest=True))
        else:
            keep(ns, tag + '-unknown')
            # A Settings page the app opened: back to the app. Any other screen is left alone.
            if 'com.android.settings' in sh('dumpsys window | grep mCurrentFocus'):
                sh('input keyevent 4')
        time.sleep(3)
    keep(dump(), tag + '-timeout')
    return False


def uid():
    return sh('stat -c %%u /data/user/0/%s' % PKG).strip()


def put(name, text):
    local = os.path.join(RAW, 'push-' + name)
    with open(local, 'w', newline='\n') as f:
        f.write(text)
    adb('push', local, '/data/local/tmp/' + name)
    os.remove(local)
    u = uid()
    sh('cp /data/local/tmp/%s %s/%s && rm /data/local/tmp/%s && chown %s:%s %s/%s && chmod 600 %s/%s && restorecon %s/%s'
       % (name, DATA, name, name, u, u, DATA, name, DATA, name, DATA, name))


def configure(port, key):
    opts = {'custom-rendezvous-server': '10.0.2.2:%d' % port, 'key': key, 'enable-lan-discovery': 'N',
            'enable-check-update': 'N'}
    put('RustDesk2.toml', "rendezvous_server = ''\nnat_type = 0\nserial = 0\n\n[options]\n"
        + ''.join("%s = '%s'\n" % kv for kv in opts.items()))
    log('  config: %s' % ' '.join(sh('ls -Z %s/RustDesk2.toml' % DATA).split()[:1]))


def card():
    """The "Share screen" card: its ID and the status under it."""
    for n in dump():
        m = re.search(r'^ID\n([\d ]{6,16})\n', label(n), re.M)
        if m:
            lines = label(n).splitlines()
            return m.group(1).replace(' ', ''), lines[-1] if lines else ''
    return '', ''


def spawn(cmd, name, cwd=None):
    f = open(os.path.join(RAW, name + '.out'), 'ab')
    return subprocess.Popen(cmd, stdout=f, stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL, cwd=cwd)


def stop(p):
    if p is None:
        return
    p.kill()
    try:
        p.wait(10)
    except subprocess.TimeoutExpired:
        pass


def server_up(tag):
    d = os.path.join(WORK, 'hbbs-' + tag)
    shutil.rmtree(d, ignore_errors=True)
    os.makedirs(d)
    p = spawn([HBBS, '-p', str(SRV)], 'hbbs-' + tag, cwd=d)
    pub = os.path.join(d, 'id_ed25519.pub')
    for _ in range(40):
        if os.path.exists(pub) and os.path.getsize(pub) > 0:
            break
        time.sleep(0.5)
    time.sleep(2)
    return p, open(pub).read().strip()


def install(build, apk):
    log('--- %s build: install' % build)
    sh('am force-stop ' + PKG)
    adb('uninstall', PKG, timeout=120)
    log('  install: %s' % adb('install', apk, timeout=300).strip().splitlines()[-1:])
    log('  version: %s' % ' '.join(re.findall(r'versionName=\S+', sh('dumpsys package %s' % PKG))[:1]))
    # Granted here, so the start asks for neither: the overlay one opens a Settings page.
    for grant in ('pm grant %s android.permission.POST_NOTIFICATIONS', 'appops set %s SYSTEM_ALERT_WINDOW allow',
                  'appops set %s PROJECT_MEDIA allow'):
        sh(grant % PKG)
    # A first start makes the data directory; the config goes in before the service ever runs.
    sh('monkey -p %s -c android.intent.category.LAUNCHER 1' % PKG)
    time.sleep(20)
    ns = dump()
    if find(ns, r'^Close app$'):
        tap(find(ns, r'^Close app$'))
        time.sleep(8)


def phase(build, delay):
    global MYID
    tag = '%s-%s' % (build, 'direct' if not delay else '%dms' % delay)
    name = '%s build, %s' % (build, 'no delay' if not delay else 'answers %d ms late' % delay)
    log('--- %s' % name)
    sh('am force-stop ' + PKG)
    time.sleep(2)
    srv, key = server_up(tag)
    relay = None
    stats = os.path.join(OUT, tag + '-relay.txt')
    if delay:
        relay = spawn([sys.executable, os.path.join(HERE, 'udpdelay.py'), str(FRONT), '127.0.0.1', str(SRV), str(delay), stats], 'relay-' + tag)
        time.sleep(1)
    configure(FRONT if delay else SRV, key)
    sh('logcat -c')
    check('%s: the service started' % name, start_service(tag))
    time.sleep(WAIT)
    MYID, status = card()
    check('%s: the device has an ID' % name, bool(MYID))
    keep(dump(), tag)
    log('  status on the Share screen card: %s' % (status or 'not read'))
    lat = [re.sub(r'^.*?(Latency of)', r'\1', l.strip()) for l in adb('logcat', '-d', timeout=60).splitlines() if 'Latency of' in l]
    log('  "Latency of" lines in logcat: %d%s' % (len(lat), ''.join('\n            ' + l for l in lat[:4])))
    answers = 0
    if delay:
        try:
            for line in open(stats):
                log('  relay: ' + line.strip())
                m = re.match(r'to device\s+register_(?:peer|pk)_response (\d+)', line)
                if m:
                    answers += int(m.group(1))
        except OSError:
            log('  relay: no stats')
        check('%s: the server answered the registrations, and the answers reached the device' % name, answers >= 3, '%d answers' % answers)
    if delay and build == 'before':
        check('%s: the card says Connecting, though the device is registered: the bug' % name, status == STATUS[1], status)
    else:
        check('%s: the card says Ready' % name, status == 'Ready', status)
    sh('am force-stop ' + PKG)
    stop(relay)
    stop(srv)


adb('wait-for-device')
log('Android %s, API %s, %s' % (sh('getprop ro.build.version.release').strip(), sh('getprop ro.build.version.sdk').strip(),
                                sh('getprop ro.product.cpu.abi').strip()))
sh('settings put secure immersive_mode_confirmations confirmed')
adb('root')
time.sleep(3)
adb('wait-for-device')
# The launcher of a just-booted emulator stalls under load; let it settle before anything starts.
time.sleep(45)
for build, apk in (('before', BEFORE), ('after', AFTER)):
    install(build, apk)
    phase(build, 0)
    for d in DELAYS:
        phase(build, d)
log('%d checks failed%s' % (len(FAILS), ': ' + '; '.join(FAILS) if FAILS else ''))
sys.exit(1 if FAILS else 0)
