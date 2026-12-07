#!/usr/bin/env python3
r"""
setup_pack.py - builds the Setup Pack from the owner's RetroBat drive.

Steven, 2026-12-07: "everyone can get my exact current setup, apart from the
games". The pack is everything that makes his RetroBat look and work the way
it does, with NO game files in it:

  art-<shelf>.zip   roms\<shelf>\images\** (box art, logos, screenshots, fanart,
                    series pictures). Waits in _Wizard\SetupPack until a game
                    with that file name is on the drive, then it is put in place.
  info.zip          info\<shelf>.xml: his game lists without play counts, times,
                    hidden flags, videos or manuals (names, descriptions,
                    players, genres, series, the art paths).
                    windows\*.bat|*.url: the browser-game shortcuts (web links).
  theme.zip         his console intro videos and the Browser Games collection
                    look (videos, pictures, layouts) for the ckau-book theme.
  splash.zip        his RetroBat start-up videos.
  pack.json         what is in the pack (size + SHA-256 of every zip) and the
                    start-up video settings. Lives in the repo at setup-pack/.

Never in the pack: any game file, Steam or Jackbox, the Zelda and Pokemon
collections, game preview videos, manuals.

    python3 setup_pack.py <RetroBat folder> <output folder> <version>
"""
import hashlib, json, os, re, sys, zipfile
import xml.etree.ElementTree as ET

SKIP_SHELVES = {'steam', 'jackbox'}                 # his Steam / Jackbox setup stays his
KEEP_FIELDS = ['path', 'name', 'desc', 'rating', 'releasedate', 'developer', 'publisher', 'genre',
               'players', 'family', 'region', 'lang', 'arcadesystemname', 'image', 'thumbnail',
               'marquee', 'fanart', 'multidisk']
ART_FIELDS = ['image', 'thumbnail', 'marquee', 'fanart']
THEME_SKIP = re.compile(r'^(zelda|pokemon|jackbox|steam)\.', re.I)   # steam.mp4 ships with the wizard already
THEME_SINCE = 1788220800  # 2026-09-01: his own intros are the ones newer than the theme's


def sha(p):
    h = hashlib.sha256()
    with open(p, 'rb') as f:
        for b in iter(lambda: f.read(1 << 20), b''):
            h.update(b)
    return h.hexdigest()


def zip_dir(out, items):
    """items: list of (path on disk, name in zip). Written as .part and renamed when complete, and
    skipped when already there, so a run cut short picks up where it stopped (the USB drive is slow)."""
    if os.path.exists(out):
        return
    with zipfile.ZipFile(out + '.part', 'w', zipfile.ZIP_STORED) as z:   # pictures and videos are compressed already
        for src, arc in sorted(items, key=lambda x: x[1]):
            z.write(src, arc)
    os.replace(out + '.part', out)
    print('made', os.path.basename(out), flush=True)


def main(root, outdir, version):
    os.makedirs(outdir, exist_ok=True)
    roms = os.path.join(root, 'roms')
    assets = []
    shelves = sorted(d for d in os.listdir(roms) if os.path.isdir(os.path.join(roms, d)) and d.lower() not in SKIP_SHELVES)

    # --- art, one zip per shelf ---
    for sh in shelves:
        img = os.path.join(roms, sh, 'images')
        if not os.path.isdir(img):
            continue
        items = []
        for dp, _, fs in os.walk(img):
            for f in fs:
                if f.lower().endswith(('.bak', '.tmp')):
                    continue
                full = os.path.join(dp, f)
                items.append((full, os.path.relpath(full, os.path.join(roms, sh)).replace(os.sep, '/')))
        if items:
            name = 'art-%s.zip' % sh
            zip_dir(os.path.join(outdir, name), items)
            assets.append({'name': name, 'kind': 'art', 'shelf': sh})

    # --- game info + browser-game shortcuts ---
    info_items, tmp = [], os.path.join(outdir, '_info')
    os.makedirs(tmp, exist_ok=True)
    games = 0
    for sh in shelves:
        gl = os.path.join(roms, sh, 'gamelist.xml')
        if not os.path.isfile(gl):
            continue
        try:
            tree = ET.parse(gl)
        except ET.ParseError:
            continue
        out = ET.Element('gameList')
        for g in tree.getroot().findall('game'):
            p = g.findtext('path')
            if not p:
                continue
            ng = ET.SubElement(out, 'game')
            for k in KEEP_FIELDS:
                v = g.findtext(k)
                if v is not None and v.strip() != '':
                    ET.SubElement(ng, k).text = v
            games += 1
        if len(out):
            ET.indent(out, '\t')
            dst = os.path.join(tmp, sh + '.xml')
            ET.ElementTree(out).write(dst, encoding='utf-8', xml_declaration=True)
            info_items.append((dst, 'info/%s.xml' % sh))
    win = os.path.join(roms, 'windows')
    if os.path.isdir(win):
        for f in os.listdir(win):
            if f.lower().endswith(('.bat', '.url')) and os.path.isfile(os.path.join(win, f)):
                info_items.append((os.path.join(win, f), 'windows/' + f))
    zip_dir(os.path.join(outdir, 'info.zip'), info_items)
    assets.append({'name': 'info.zip', 'kind': 'info'})

    # --- theme: Browser Games collection look + his console intros ---
    es = os.path.join(root, 'emulationstation', '.emulationstation')
    th_items, seen = [], set()
    safe = os.path.join(root, '_Wizard', 'Owner', 'theme-assets')
    if os.path.isdir(safe):
        for f in os.listdir(safe):
            if not THEME_SKIP.match(f) and os.path.isfile(os.path.join(safe, f)):
                th_items.append((os.path.join(safe, f), f)); seen.add(f.lower())
    vids = os.path.join(es, 'themes', 'ckau-book', '_inc', 'videos')
    if os.path.isdir(vids):
        for f in os.listdir(vids):
            full = os.path.join(vids, f)
            if f.lower().endswith('.mp4') and not THEME_SKIP.match(f) and f.lower() not in seen and os.path.getmtime(full) >= THEME_SINCE:
                th_items.append((full, f))
    zip_dir(os.path.join(outdir, 'theme.zip'), th_items)
    assets.append({'name': 'theme.zip', 'kind': 'theme'})

    # --- RetroBat start-up videos ---
    sp = os.path.join(es, 'video')
    sp_items = [(os.path.join(sp, f), f) for f in os.listdir(sp) if f.lower().endswith('.mp4')] if os.path.isdir(sp) else []
    zip_dir(os.path.join(outdir, 'splash.zip'), sp_items)
    assets.append({'name': 'splash.zip', 'kind': 'splash'})

    splash = {}
    ini = os.path.join(root, 'retrobat.ini')
    if os.path.isfile(ini):
        sec = ''
        for l in open(ini, encoding='utf-8', errors='replace'):
            l = l.strip()
            if l.startswith('['):
                sec = l
            elif sec == '[SplashScreen]' and '=' in l and not l.startswith(';'):
                k, v = l.split('=', 1)
                splash[k.strip()] = v.strip()

    for a in assets:
        p = os.path.join(outdir, a['name'])
        a['size'] = os.path.getsize(p)
        a['sha256'] = sha(p)
    pack = {'version': version, 'games': games, 'splash': splash, 'assets': assets,
            'note': 'Steven\'s RetroBat setup without any game files. Read by SetupPack.ps1.'}
    with open(os.path.join(outdir, 'pack.json'), 'w', encoding='utf-8') as f:
        json.dump(pack, f, indent=1)
    total = sum(a['size'] for a in assets)
    print('%d files, %.0f MB, %d game entries' % (len(assets), total / 1048576, games))
    for a in assets:
        if a['size'] > 1900 * 1048576:
            print('TOO BIG for a release file:', a['name'])


if __name__ == '__main__':
    main(sys.argv[1], sys.argv[2], sys.argv[3])
