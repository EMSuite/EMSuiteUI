#!/usr/bin/env python3
"""Writes Tests/ShellOrientationTests/Fixtures/orix-pyxem.json: what orix and pyxem draw, for ShellOrientation's tests.

Every number comes from the calls a user of the packages makes, with their defaults:
  keys        pyxem's own legend of an orientation map (`get_ipf_outline`): the corners' names and places; orix's
              `DirectionColorKeyTSL` colours of random directions, for the eleven Laue groups.
  points      `(~O).outer(Miller.symmetrise(unique=True))` in the stereographic plane, upper hemisphere (what
              `Orientation.scatter("pf")`-style plots draw), and the IPF places of `O * v`.
  densities   `pole_density_function` (1 degree bins, 5 degree sigma) of a rolling and a basal texture, at bin centres; beside
              an inverse pole figure's, what the same call gives in the same bins for a sample without texture.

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


def even(count=1_000_000):
    """Directions spread evenly over the sphere (the Fibonacci lattice): a sample without texture, without the noise of chance."""
    n = np.arange(count)
    z, azimuth = 1 - (2 * n + 1) / count, n * np.pi * (3 - np.sqrt(5))
    ring = np.sqrt(1 - z**2)
    return Vector3d(np.column_stack((ring * np.cos(azimuth), ring * np.sin(azimuth), z)))


def texture(euler, phase, family, axis):
    """One pole figure and one inverse pole figure: densities at a spread of bins and the points of the first orientations."""
    group = phase.point_group
    o = Orientation.from_euler(euler, symmetry=group, degrees=True)
    key = "hkil" if len(family) == 4 else "hkl"
    poles = Miller(**{key: [family]}, phase=phase).symmetrise(unique=True).unit
    t = (~o).outer(poles)
    pf, _ = pole_density_function(Vector3d(t.data.reshape(-1, 3)))
    ipf, _ = pole_density_function(Vector3d((o * axis).data), symmetry=group)

    flat, _ = pole_density_function(even(), symmetry=group)

    def at_bins(h, count, *more):
        # The middle of a bin on the sphere: halfway between its edges in azimuth and in the cosine of the tilt.
        inside = np.argwhere(~np.ma.getmaskarray(h))
        chosen = inside[rng.choice(len(inside), min(count, len(inside)), replace=False)]
        i, j = chosen.T
        n, m = h.shape
        azimuth, cosine = (i + 0.5) / n * 2 * np.pi, 1 - (j + 0.5) / m
        sine = np.sqrt(1 - cosine**2)
        v = np.column_stack((sine * np.cos(azimuth), sine * np.sin(azimuth), cosine))
        return r(v, 12), *(r(np.ma.getdata(a)[i, j], 9) for a in (h, *more))

    first = o[:3]
    pv = Vector3d((~first).outer(poles).data.reshape(-1, 3))
    pv = pv[pv.z >= 0]
    iv = (first * axis).in_fundamental_sector(group)
    pd, pn = at_bins(pf, 400)
    id_, in_, if_ = at_bins(ipf, 400, flat)
    return {
        "euler": euler.tolist(),
        "group": group.name,
        "family": list(family),
        "axis": r(axis.data.ravel()),
        "lattice": list(phase.structure.lattice.abcABG()),
        "polePoints": r(np.column_stack(up.vector2xy(pv))),
        "inversePolePoints": r(np.column_stack(up.vector2xy(iv))),
        "poleDirections": pd, "poleDensities": pn, "poleMaximum": float(pf.max()),
        "inverseDirections": id_, "inverseDensities": in_, "inverseFlat": if_,
        "inverseMaximum": float(ipf.max()), "inverseMaximumOverFlat": float((ipf / flat)[flat > 0.25].max()),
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
