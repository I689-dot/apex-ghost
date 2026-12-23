#!/usr/bin/env python3
"""The cars of the classes beyond GT3 (tools/godot/class-cars.json; the user, 2026-12-22: 30 cars in real classes, never
two classes in one race, every car with a real cockpit), built by the GT3s' own steps (tools/godot/build-cars.py: prep,
convert, LODs, rear lamps, debranding, parts) and added to godot/data/cars.json beside the line-up.

    python3 -I tools/godot/build-class-cars.py [--car <id>] [--keep-going] [--no-import]
    python3 -I tools/godot/build-class-cars.py --entries      (the physics, names and sounds again, no model rebuilt)

Unlike build-cars.py it never removes a car: it only adds or rebuilds the ones class-cars.json lists. The sources are
the Sketchfab downloads in ~/apex-ghost-sources/downloads/cars2/<src>/model.glb (outside the repo: the models are for
this private game only). The converter takes its hints (the car's real length) from CAR_PIPELINE."""
import importlib.util, json, os, sys

# (build-cars.py is loaded as a module: no __pycache__ left in the repo)
sys.dont_write_bytecode = True

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, '..', '..'))
SRC = os.path.expanduser('~/apex-ghost-sources/downloads/cars2')
CFG_PATH = os.path.join(HERE, 'class-cars.json')

_spec = importlib.util.spec_from_file_location('build_cars', os.path.join(HERE, 'build-cars.py'))
bc = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(bc)
# CARS_JSON=<path>: build into another copy of the cars file (a staging copy while tests read the real one)
if os.environ.get('CARS_JSON'):
    bc.CARS_JSON = os.path.abspath(os.environ['CARS_JSON'])


_run = bc.run


def run(cmd, tag):
    """build-cars.py's steps, with the modelled badges off (debrand-mesh.json) before the levels of detail are made: the
    simplifier melted the GT3 RS's doubled bonnet and its lettering into the panels round them, past removing."""
    if tag == 'lods':
        _run(['node', os.path.join(HERE, 'debrand-mesh.mjs'), os.path.basename(cmd[2])[:-4], cmd[2]], 'badges first')
    _run(cmd, tag)


bc.run = run


def specs_of(cfg, c):
    """The car's physics: its profile, then its own values ("_why" notes left out)."""
    s = {k: v for k, v in cfg['profiles'][c['profile']].items() if not k.startswith('_')}
    s.update(c.get('specs', {}))
    return s


# what CockpitCamera adds to an entry's eye (EYE_FORWARD, EYE_UP): "eye" in class-cars.json is where the race looks from
EYE_FORWARD, EYE_UP = 0.2, 0.02


def stored_eye(e):
    return [e[0], round(e[1] - EYE_UP, 4), round(e[2] - EYE_FORWARD, 4)]


def wheel_steering(w):
    """The entry's steering for a wheel cut out by cut-wheel.mjs."""
    return {'position': w['centre'], 'axis': w['axis'], 'diameter': round(2 * w['r'] - 0.02, 3)}


def entry_for(cid, c, specs):
    """A new cars.json entry: what install() keeps (the physics, names, colour); it fills the model's fields."""
    return {
        'id': cid, 'name': c['name'], 'manufacturer': c['maker'], 'year': c['year'], 'category': c['class'],
        'carClass': c['class'], 'color': c['color'], 'specs': specs, 'role': None,
        'info': {'engine': c['engine'], 'gearbox': c['gearbox'], 'team': c['team']},
        'sound': c.get('sound'),
        # the materials CarPaint cannot tell by name: {paint, hide, rim, plain, tyre: [material names]}
        'materials': c.get('materials', {}),
    }


def main():
    cfg = json.load(open(CFG_PATH))
    only = sys.argv[sys.argv.index('--car') + 1] if '--car' in sys.argv else None
    os.makedirs(bc.WORK, exist_ok=True)
    data = json.load(open(bc.CARS_JSON))
    failed = []
    for cid, c in cfg['cars'].items():
        if only and cid != only:
            continue
        specs = specs_of(cfg, c)
        e = next((x for x in data['cars'] if x['id'] == cid), None)
        if e is None:
            data['cars'].append(entry_for(cid, c, specs))
        else:
            # a rebuild takes the config's physics and names (class-cars.json is their source, cars.json is built)
            e.update({k: v for k, v in entry_for(cid, c, specs).items() if k != 'id'})
        if '--entries' in sys.argv:
            # a hand-set eye applies to a built car too
            built = next(x for x in data['cars'] if x['id'] == cid)
            if 'eye' in c and built.get('cockpitCamera'):
                built['cockpitCamera']['position'] = stored_eye(c['eye'])
            if 'wheel' in c:
                built['steering'] = wheel_steering(c['wheel'])
            continue
        # build-cars.py's per-car settings: the download's folder and file, prep, hand-set eye / steering
        bcfg = {'dir': c['src'], 'model': 'model.glb', 'prep': c.get('prep', {'rename': True})}
        for k in ('eye', 'steering', 'hasInterior', 'tail'):
            if k in c:
                bcfg[k] = stored_eye(c[k]) if k == 'eye' else c[k]
        if 'wheel' in c:
            bcfg['steering'] = wheel_steering(c['wheel'])
        try:
            os.environ['CAR_PIPELINE'] = json.dumps({k: c[k] for k in ('realLengthM', 'tyreRadiusM', 'flipFront') if k in c})
            meta, out, png = bc.build(SRC, cid, bcfg)
            if 'wheel' in c:
                bc.run(['node', os.path.join(HERE, 'cut-wheel.mjs'), json.dumps(c['wheel'])] + [os.path.join(out, f) for f in ('cockpit.glb', 'lod0.glb', 'lod1.glb')], 'wheel')
            # no steering wheel found by name (it is part of the dash's mesh): the converter's eye search, and a wheel
            # that does not turn until the model's wheel is cut out (a hand-set "steering" in class-cars.json)
            if not (bcfg.get('steering') or meta.get('steering') or {}).get('position') and 'eye' not in bcfg:
                print(f'   {cid}: no steering wheel found: the eye search is used, the wheel does not turn')
                bcfg['eye'] = meta['cockpitCamera']['position']
                bcfg['steering'] = None
            bc.install(cid, bcfg, meta, out, png, data['cars'])
            # install() names it 'godot-m6'; these are the class cars
            next(x for x in data['cars'] if x['id'] == cid)['source'] = 'godot-classes'
        except Exception as ex:
            failed.append(cid)
            print(f'!! {cid}: {ex}')
            # a new car that did not build leaves no entry (one without models would fail every load)
            if e is None:
                data['cars'] = [x for x in data['cars'] if x['id'] != cid]
            if '--keep-going' not in sys.argv:
                raise
    # (--entries: a car never built has no models: no entry for it)
    data['cars'] = [x for x in data['cars'] if x.get('lods') or x['id'] not in cfg['cars']]
    bc.repoint(data['cars'])
    json.dump(data, open(bc.CARS_JSON, 'w'), indent=1)
    print('failed:', failed or 'none')
    if '--no-import' not in sys.argv and '--entries' not in sys.argv:
        bc.import_models()


if __name__ == '__main__':
    main()
