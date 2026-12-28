#!/usr/bin/env python3
"""Writes Tests/ShellOrientationTests/Fixtures/orix-pyxem.json: what orix and pyxem draw, for ShellOrientation's tests.

Every number comes from the calls a user of the packages makes, with their defaults:
  keys        pyxem's own legend of an orientation map (`get_ipf_outline`): the corners' names and places; orix's
              `DirectionColorKeyTSL` colours of random directions, for the eleven Laue groups.
  points      `(~O).outer(Miller.symmetrise(unique=True))` in the stereographic plane, upper hemisphere (what
              `Orientation.scatter("pf")`-style plots draw), and the IPF places of `O * v`.
  densities   `pole_density_function` (1 degree bins, 5 degree sigma) of a rolling and a basal texture, in the bins that are as wide as
              high; and the density smoothed on the sphere, summed over orix's poles and symmetry one by one.

    python3 -m venv v && v/bin/pip install orix==0.15.0 pyxem==0.21.0 && v/bin/python tools/shell_orientation_reference.py
"""
import json
import pathlib
import re
import warnings

warnings.filterwarnings("ignore")
import numpy as np
import orix
import pyxem
from diffpy.structure import Lattice, Structure
from orix.crystal_map import Phase
from orix.measure import pole_density_function
from orix.plot import DirectionColorKeyTSL
from orix.projections import StereographicProjection
from orix.quaternion import Orientation, symmetry
from orix.vector import Miller, Vector3d
from pyxem.signals.indexation_results import get_ipf_outline

rng = np.random.default_rng(20261228)
more = np.random.default_rng(309)
up = StereographicProjection(pole=-1)


def r(a, digits=10):
    return np.round(np.asarray(a, dtype=float), digits).tolist()


def keys():
    out = {}
    for name in ["-1", "2/m", "mmm", "4/m", "4/mmm", "-3", "-3m", "6/m", "6/mmm", "m-3", "m-3m"]:
        phase = Phase(point_group=name)
        group = phase.point_group
        sector = group.fundamental_sector
        labels = []
        if sector.vertices.size:
            _, texts, _, _ = get_ipf_outline(phase)
            for text in texts.kwargs["texts"]:
                labels.append([int(b or -int(a)) for a, b in re.findall(r"\\bar\{(\d+)\}|(\d+)", str(text))])
        x, y = up.vector2xy(sector.vertices)
        v = Vector3d(rng.normal(size=(40, 3))).unit
        out[name] = {
            "labels": labels,
            "corners": r(np.column_stack((x, y))) if sector.vertices.size else [],
            "directions": r(v.data, 12),
            "colours": r(DirectionColorKeyTSL(group).direction2color(v)),
        }
    return out


def rolling():
    """Copper, brass, S, Goss and cube with their sample-symmetric partners, 5 degrees of spread."""
    euler = []
    for a, b, c in [(90, 35, 45), (35, 45, 90), (59, 37, 63), (0, 45, 90), (0, 0, 0)]:
        for v in [(a, b, c), (180 - a, b, 360 - c), (180 + a, b, c), (360 - a, b, 360 - c)]:
            euler.append(np.array(v) + rng.normal(0, 5, (15, 3)))
    return np.round(np.concatenate(euler), 6)


def on_the_sphere(v, axes, group=None, sigma=5):
    """The density at `v` in multiples of random: every axis spread by the von Mises-Fisher kernel of `sigma` degrees, one term for
    each axis, each end and each operation of the Laue group. No bins, no grid."""
    k = 1 / np.deg2rad(sigma) ** 2
    copies = axes.data.reshape(-1, 3)
    if group is not None:
        copies = np.concatenate([(g * axes).data.reshape(-1, 3) for g in group])
    out = 0
    for end in (copies, -copies):
        out = out + np.exp(k * (v @ end.T - 1)).mean(axis=1) / 2
    return r(out * 2 * k / (1 - np.exp(-2 * k)), 9)


def texture(euler, phase, family, axis):
    """One pole figure and one inverse pole figure: densities and the points of the first orientations."""
    group = phase.point_group
    o = Orientation.from_euler(euler, symmetry=group, degrees=True)
    key = "hkil" if len(family) == 4 else "hkl"
    poles = Miller(**{key: [family]}, phase=phase).symmetrise(unique=True).unit
    t = (~o).outer(poles)
    pf, _ = pole_density_function(Vector3d(t.data.reshape(-1, 3)))

    # orix's bins are as wide as high where the sine squared of the tilt is (1 / 90) / (1 degree): a Gaussian of 5 bins is 4 degrees there.
    n, m = pf.shape
    j = np.arange(m)
    j = j[np.abs(1 - (1 - (j + 0.5) / m) ** 2 - (1 / 90) / np.deg2rad(1)) < 0.02]
    i, j = (a.ravel() for a in np.meshgrid(np.arange(0, n, 5), j, indexing="ij"))
    square = Vector3d.from_polar(azimuth=(i + 0.5) / n * 2 * np.pi, polar=np.arccos(1 - (j + 0.5) / m)).data
    anywhere = Vector3d(more.normal(size=(300, 3))).unit
    up_there = np.where(anywhere.data[:, 2:] < 0, -1, 1) * anywhere.data
    # In the sector: anywhere, and along its borders and at its corners.
    sector, borders = group.fundamental_sector, []
    corners = sector.vertices.data
    for a, b in zip(corners, np.roll(corners, 1, axis=0)):
        borders += [a + t * (b - a) for t in np.linspace(0, 1, 8)]
    inside = np.concatenate((anywhere.in_fundamental_sector(group).data, Vector3d(np.array(borders)).unit.data))

    first = o[:3]
    pv = Vector3d((~first).outer(poles).data.reshape(-1, 3))
    pv = pv[pv.z >= 0]
    iv = (first * axis).in_fundamental_sector(group)
    return {
        "euler": euler.tolist(),
        "group": group.name,
        "family": list(family),
        "axis": r(axis.data.ravel()),
        "lattice": list(phase.structure.lattice.abcABG()),
        "polePoints": r(np.column_stack(up.vector2xy(pv))),
        "inversePolePoints": r(np.column_stack(up.vector2xy(iv))),
        "squareBins": r(square, 12), "squareBinDensities": r(np.ma.getdata(pf)[i, j], 9),
        "poleDirections": r(up_there, 12), "poleDensities": on_the_sphere(up_there, t),
        "inverseDirections": r(inside, 12), "inverseDensities": on_the_sphere(inside, o * axis, group),
    }


cubic = Phase(point_group="m-3m")
titanium = Phase(point_group="6/mmm", structure=Structure(lattice=Lattice(2.95, 2.95, 4.684, 90, 90, 120)))
basal = np.round(np.column_stack((rng.uniform(0, 360, 300), np.abs(rng.normal(0, 25, 300)), rng.uniform(0, 360, 300))), 6)
out = {
    "orix": orix.__version__,
    "pyxem": pyxem.__version__,
    "keys": keys(),
    "textures": [
        texture(rolling(), cubic, (1, 1, 1), Vector3d.zvector()),
        texture(basal, titanium, (1, 0, -1, 1), Vector3d.xvector()),
    ],
}
path = pathlib.Path(__file__).parent.parent / "Tests/ShellOrientationTests/Fixtures/orix-pyxem.json"
path.parent.mkdir(parents=True, exist_ok=True)
path.write_text(json.dumps(out, separators=(",", ":")) + "\n")
print(path.stat().st_size, "bytes")
for name, k in out["keys"].items():
    print(name, k["labels"], k["corners"])
