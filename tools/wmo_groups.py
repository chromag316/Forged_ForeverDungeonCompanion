"""Writes the world box of every room (WMO group) of the dungeons whose bosses get
a skull on the map, read from the WoW Forever client (dev only, not shipped).
tools/build_data.py reads it (--wmo-groups) to tell which floor a boss is on.

Uses Forged_ForeverDungeonMaps' tools (cascx and its WDT/ADT/WMO readers):

    python -I tools/wmo_groups.py <Forged_ForeverDungeonMaps/tools> <out.json>

The JSON: { map ID: [[WMO group ID, minX, minY, minZ, maxX, maxY, maxZ], ...] } in
world yards. Files are cached in tools/.cache.
"""
import json
import os
import struct
import sys

HERE = os.path.dirname(os.path.abspath(__file__))


def main(maps_tools, out):
    sys.path.insert(0, maps_tools)
    sys.path.insert(0, HERE)
    import build_maps as bm
    import wdc5
    import wmo
    from build_data import VIEW_UIMAPS
    bm.CACHE = cache = os.path.join(HERE, ".cache")

    bm.extract([(bm.MAP_DB2, "db2/Map.db2")])
    maps = wdc5.read(os.path.join(cache, "db2/Map.db2"), str_fields=(bm.MAP_NAME,))["rows"]
    wdt_ids = {m: maps[m]["vals"][bm.MAP_WDT] for m in VIEW_UIMAPS if m in maps and maps[m]["vals"][bm.MAP_WDT]}
    bm.extract([(f, "wdt/%d.wdt" % m) for m, f in wdt_ids.items()])
    places = {}
    for m in wdt_ids:
        path = os.path.join(cache, "wdt/%d.wdt" % m)
        if not os.path.exists(path):
            continue
        modf, terrain = bm.read_wdt(path)
        places[m] = [modf] if modf else []
        bm.extract([(t[2], "obj0/%d.adt" % t[2]) for t in terrain if t[2]])
        for t in terrain:
            adt = os.path.join(cache, "obj0/%d.adt" % t[2])
            if t[2] and os.path.exists(adt):
                places[m] += list(bm.read_adt_wmos(adt).values())
    bm.extract([(p["fid"], "wmo/%d.wmo" % p["fid"]) for ps in places.values() for p in ps])
    roots = {}
    for ps in places.values():
        for p in ps:
            path = os.path.join(cache, "wmo/%d.wmo" % p["fid"])
            if os.path.exists(path) and p["fid"] not in roots:
                roots[p["fid"]] = wmo.root(path)
    bm.extract([(g, "group/%d.wmo" % g) for r in roots.values() for g in r["gfids"][:r["nGroups"]] if g])

    result = {}
    for m, ps in places.items():
        boxes = []
        for p in ps:
            r = roots.get(p["fid"])
            if not r:
                continue
            if p["adt"]:
                f, _ = bm.transform(p)
            else:  # a WMO-only map: world = the WMO's coordinates turned 180 degrees
                f = lambda x, y, z: (-x, -y, z)
            for i, g in enumerate(r["groups"]):
                gfid = r["gfids"][i] if i < len(r["gfids"]) else 0
                path = os.path.join(cache, "group/%d.wmo" % gfid)
                if not gfid or not os.path.exists(path):
                    continue
                uid = None
                for tag, body in bm.chunks(open(path, "rb").read()):
                    if tag == "MOGP":
                        uid = struct.unpack_from("<I", body, 56)[0]  # the group's unique ID
                        break
                x0, y0, z0, x1, y1, z1 = g["bbox"]
                pts = [f(x, y, z) for x in (x0, x1) for y in (y0, y1) for z in (z0, z1)]
                boxes.append([uid] + [min(q[k] for q in pts) for k in range(3)] + [max(q[k] for q in pts) for k in range(3)])
        result[m] = boxes
        print(m, len(boxes), "rooms")
    with open(out, "w") as fh:
        json.dump(result, fh)


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(sys.argv[1], sys.argv[2])
