"""Writes the shared files of the Cargo Earth dash phone, which fits any car.

python tools/make-dash-phone.py

The part itself is not a file: the game side builds it for each car while the car loads
(mod/cargo_earth/lua/ge/extensions/cargoEarth/dash.lua). It needs these, in mod/cargo_earth/vehicles/common/cargo_earth_phone/:
  cargo_earth_phone.dae               the phone mesh, turned every YAW_STEP degrees from -YAW_MAX to YAW_MAX, so each
                                      car uses the turn that faces its driver (names cargo_earth_phone_body_yp30, ..._ym5),
                                      and the same for the landscape phone (cargo_earth_phone_land_body_yp30, ...)
  cargo_earth_phone.materials.json    the case and the screen (the screen shows the vehicle web view @cargo_earth_phone)
  cargo_earth_phone.interaction.json  the input actions: grid cell (c, r) runs cargoEarthTap_<c>_<r>, which asks
                                      the part's controller (lua/vehicle/controller/cargoEarthPhone.lua) to click there;
                                      the buttons beside the phone run cargoEarthButton_<id>

Keep COLS, ROWS, YAW_STEP and YAW_MAX the same as in dash.lua.
"""
import json
import os
import importlib.util

ROOT = os.path.join(os.path.dirname(__file__), '..', 'mod', 'cargo_earth', 'vehicles')
COLS, ROWS = 6, 12
# the landscape phone (Settings › Dash phone shape): the grid turned, 12 across and 6 down (dash.lua M.SHAPES.land)
LAND_COLS, LAND_ROWS = 12, 6
YAW_STEP, YAW_MAX = 5, 70


def suffix(yaw): return '_y%s%d' % ('m' if yaw < 0 else 'p', abs(yaw))


def action(col, row): return 'cargoEarthTap_%d_%d' % (col, row)


# the buttons beside the phone: keep the same as M.BUTTONS in dash.lua. What each does changes with the phone's screen
# (the game shows that when you point at one); these titles are only the fallback.
BUTTONS = [('l1', 'Phone button, left top'), ('l2', 'Phone button, left middle'), ('l3', 'Phone button, left bottom'),
           ('r1', 'Phone button, right top'), ('r2', 'Phone button, right middle'), ('r3', 'Phone button, right bottom'),
           ('b1', 'Phone: Work'), ('b2', 'Phone: Map'), ('b3', 'Phone: Radio'), ('b4', 'Phone: Menu')]


# screen brightness: the game's own screens use 500 nits; a phone is a bit brighter so it reads in daylight
SCREEN_NITS = 700

MATERIALS = {
    'cargo_earth_phone_screen': {
        'name': 'cargo_earth_phone_screen', 'mapTo': 'cargo_earth_phone_screen', 'class': 'Material',
        # set up like the game's own screens (e.g. the UTV's gauges and navigation screen): the page is ONLY the
        # emissive map, lit at a fixed brightness in nits, over a near-black glass. With the page as the base colour
        # too, the cabin's light shaded it and it looked grey and washed out.
        'Stages': [{'baseColorFactor': [0.02, 0.02, 0.02, 1], 'emissive': True, 'emissiveMap': '@cargo_earth_phone',
                    'emissiveFactor': [1, 1, 1], 'emissiveIntensityNits': SCREEN_NITS,
                    'roughnessFactor': 0.15, 'metallicFactor': 0}, {}, {}, {}],
        'dynamicCubemap': True,
        'materialTag0': 'beamng', 'materialTag1': 'vehicle', 'version': 1.5,
    },
    'cargo_earth_phone_body': {
        'name': 'cargo_earth_phone_body', 'mapTo': 'cargo_earth_phone_body', 'class': 'Material',
        'Stages': [{'baseColorFactor': [0.06, 0.06, 0.055, 1], 'roughnessFactor': 0.55, 'metallicFactor': 0}, {}, {}, {}],
        'materialTag0': 'beamng', 'materialTag1': 'vehicle', 'version': 1.5,
    },
}


def interaction():
    actions = {}
    cells = sorted({(c, r) for r in range(1, ROWS + 1) for c in range(1, COLS + 1)} |
                   {(c, r) for r in range(1, LAND_ROWS + 1) for c in range(1, LAND_COLS + 1)}, key=lambda cr: (cr[1], cr[0]))
    for col, row in cells:
            actions[action(col, row)] = {
                'title': 'Phone screen', 'ctx': 'vlua', 'cat': 'vehicle_specific',
                'onDown': 'controller.getControllerSafe("cargoEarthPhone").tap(%d, %d)' % (col, row),
            }
    for name, title in BUTTONS:
        actions['cargoEarthButton_' + name] = {
            'title': title, 'ctx': 'vlua', 'cat': 'vehicle_specific',
            'onDown': 'controller.getControllerSafe("cargoEarthPhone").button("%s")' % name,
        }
    return {'fileversion': 2, 'actions': actions}


def write_json(path, data):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, 'w', encoding='utf-8') as f:
        json.dump(data, f, indent=1)
        f.write('\n')


def load_mesh():
    spec = importlib.util.spec_from_file_location('phone_mesh', os.path.join(os.path.dirname(__file__), 'make-phone-mesh.py'))
    m = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m)
    return m


def main():
    common = os.path.join(ROOT, 'common', 'cargo_earth_phone')
    write_json(os.path.join(common, 'cargo_earth_phone.interaction.json'), interaction())
    write_json(os.path.join(common, 'cargo_earth_phone.materials.json'), MATERIALS)
    turns = [(suffix(y), y) for y in range(-YAW_MAX, YAW_MAX + 1, YAW_STEP)]
    load_mesh().write(os.path.join(common, 'cargo_earth_phone.dae'), turns, (False, True))
    print('phone meshes:', len(turns), 'turns x 2 shapes,', len(interaction()['actions']), 'input actions')


if __name__ == '__main__':
    main()
