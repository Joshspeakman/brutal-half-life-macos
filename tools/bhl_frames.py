#!/usr/bin/env python3
"""bhl_frames.py <app> <data folder> <art folder> [--force]

Frames of the game itself for the launch window's backdrop, made on the player's Mac at install time (never stored in
this project): the installed app runs its engine hidden and muted (--engine-test) through a short console script that
loads a few of the campaign's maps, gives the player the mod's weapons, turns where the view is good and takes a
snapshot; each becomes play-<n>.jpg in the art folder (1920 wide, macOS's sips).
The engine runs on a session folder of links to the data folder (its maps' node graphs, its settings and the
snapshots as copies), so nothing in the data folder is written: no saves, no settings, no play log. Frames that are
there already are kept (--force makes them again). Takes about a minute.
"""
import os, shutil, subprocess, sys, tempfile

# map, frames to wait after it loads, frames to turn right (cl_yawspeed's), fire while the snapshot is taken, weapon
SHOTS = [('c0a0', 120, 40, False, 'weapon_9mmAR'), ('c1a0', 120, 0, False, 'weapon_shotgun'), ('c1a1', 120, 0, True, 'weapon_9mmAR'),
         ('c1a2', 120, 0, False, 'weapon_shotgun'), ('c2a1', 120, 0, True, 'weapon_shotgun'), ('c4a1', 120, 0, False, 'weapon_9mmAR'),
         ('c4a2', 120, 0, True, 'weapon_9mmAR'), ('c4a2', 120, 40, False, 'weapon_shotgun')]
COPIED = {'config.cfg', 'opengl.cfg', 'settings.scr', '.xash_id', 'autoexec.cfg'}   # files the engine may write
SKIPPED = {'scrshots', 'save', '.fontcache'}                                        # never linked (made fresh)


def mirror(src, dst):
    """dst: a folder of links to src's entries; folders the engine writes into (maps, with its node graphs) as copies"""
    os.makedirs(dst, exist_ok=True)
    for name in os.listdir(src):
        s, d = os.path.join(src, name), os.path.join(dst, name)
        low = name.lower()
        if low in SKIPPED or low.endswith('.log'): continue
        if low == 'maps' and os.path.isdir(s):
            os.makedirs(d, exist_ok=True)
            for m in os.listdir(s):
                ms = os.path.join(s, m)
                if os.path.isdir(ms): shutil.copytree(ms, os.path.join(d, m), symlinks=False)
                else: os.symlink(ms, os.path.join(d, m))
        elif name in COPIED and os.path.isfile(s): shutil.copy2(s, d)
        else: os.symlink(s, d)


def script(path):
    w = lambda n: 'wait\n' * n
    lines = ['scr_conspeed 100000\ndeveloper 0\ncon_notifytime 0\nfps_max 60\n']
    for k, (m, settle, turn, fire, weapon) in enumerate(SHOTS, 1):
        lines.append(f'map {m}\n' + w(settle) + 'sv_cheats 1\ngod\nnotarget\nhud_draw 0\ncrosshair 0\nimpulse 101\n' + w(30) + f'{weapon}\n' + w(50))
        if turn: lines.append('+right\n' + w(turn) + '-right\n' + w(10))
        if fire: lines.append('+attack\n' + w(4))
        lines.append(f'snapshot scrshots/play-{k}.png\n' + w(4) + ('-attack\n' if fire else ''))
    lines.append('quit\n')
    with open(path, 'w') as f: f.write(''.join(lines))


def main():
    args = [a for a in sys.argv[1:] if not a.startswith('--')]
    if len(args) != 3: sys.exit(__doc__)
    app, data, art = (os.path.abspath(a) for a in args)
    exe = os.path.join(app, 'Contents', 'MacOS', 'BrutalHalfLife')
    if '--force' not in sys.argv and all(os.path.exists(os.path.join(art, f'play-{k}.jpg')) for k in range(1, len(SHOTS) + 1)):
        print('frames: kept'); return 0
    if not os.path.isfile(exe) or not os.path.isdir(os.path.join(data, 'bhl')): print('frames: no app or data'); return 1
    session = tempfile.mkdtemp(prefix='bhl-frames-')
    try:
        for name in os.listdir(data):
            s = os.path.join(data, name)
            if name in ('valve', 'bhl'): mirror(s, os.path.join(session, name))
            elif name in ('native-install.json', 'game-files'): os.symlink(s, os.path.join(session, name))
        os.makedirs(os.path.join(session, 'bhl', 'scrshots'))
        script(os.path.join(session, 'bhl', 'bhlframes.cfg'))
        env = {k: v for k, v in os.environ.items() if not k.startswith(('BHL_', 'SDL_', 'DYLD_', 'XASH3D_'))}
        env.update(BHL_DATA_DIR=session, W32_AUDIO_MUTE='1')
        try: subprocess.run([exe, '--engine-test', 'bhlframes.cfg'], env=env, cwd=session, capture_output=True, timeout=300)
        except subprocess.TimeoutExpired: pass
        os.makedirs(art, exist_ok=True); got = []
        for k in range(1, len(SHOTS) + 1):
            png = os.path.join(session, 'bhl', 'scrshots', f'play-{k}.png'); out = os.path.join(art, f'play-{k}.jpg')
            if not os.path.exists(png) or os.path.getsize(png) < 200000: continue      # (black: a map that didn't load)
            r = subprocess.run(['/usr/bin/sips', '-s', 'format', 'jpeg', '-s', 'formatOptions', '88', '--resampleWidth', '1920', png, '--out', out + '.part.jpg'], capture_output=True)
            if r.returncode == 0: os.replace(out + '.part.jpg', out); got.append(os.path.basename(out))
        print('frames: ' + (', '.join(got) or 'none'))
        return 0 if got else 1
    finally:
        shutil.rmtree(session, ignore_errors=True)


if __name__ == '__main__':
    sys.exit(main())
