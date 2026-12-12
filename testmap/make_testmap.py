"""Builds two test songs that use every map feature, with their own generated music.
TESTMAP A: Info 2.1 with version 3 and version 2 charts. TESTMAP B: Info / chart / lightshow 4.x.
Run again at any time; it only rewrites the two zz_testmap folders."""
import json, math, os, random, struct, wave, zlib

ROOT = os.path.join(os.environ["APPDATA"], "Godot", "app_userdata", "Lumen Slash", "maps")
RATE = 22050
random.seed(3)


# ------------------------------------------------------------ music, cover
def seconds(beat, tempo):
    t, last_b, bpm = 0.0, 0.0, 120.0
    for b, new in tempo:
        if b >= beat:
            break
        t += (b - last_b) * 60.0 / bpm
        last_b, bpm = b, new
    return t + (beat - last_b) * 60.0 / bpm


def make_music(path, beats, tempo):
    total = int((seconds(beats, tempo) + 3.0) * RATE)
    buf = [0.0] * total

    def add(at, length, fn):
        start = int(at * RATE)
        for i in range(int(length * RATE)):
            if start + i < total:
                buf[start + i] += fn(i / RATE)

    scale = [220.0, 261.6, 293.7, 329.6, 392.0, 440.0]
    for beat in range(int(beats)):
        at = seconds(beat, tempo)
        add(at, 0.16, lambda t: 0.55 * math.sin(2 * math.pi * (55 + 90 * math.exp(-t * 40)) * t) * math.exp(-t * 18))
        add(seconds(beat + 0.5, tempo), 0.05, lambda t: 0.12 * random.uniform(-1, 1) * math.exp(-t * 90))
        f = scale[(beat // 2 + beat) % len(scale)]
        add(at, 0.3, lambda t, f=f: 0.14 * math.sin(2 * math.pi * f * t) * math.exp(-t * 7))
        if beat % 8 == 0:  # a bell marks each new section
            add(at, 0.8, lambda t: 0.18 * math.sin(2 * math.pi * 880 * t) * math.exp(-t * 5))
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(b"".join(struct.pack("<h", int(max(-1, min(1, s)) * 29000)) for s in buf))
    return total / RATE


def make_cover(path, a, b):
    size = 256
    rows = b""
    for y in range(size):
        row = b"\x00"
        for x in range(size):
            c = a if (x // 32 + y // 32) % 2 == 0 else b
            row += bytes(c)
        rows += row

    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data))

    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 2, 0, 0, 0))
                + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b""))


def save(folder, name, data):
    with open(os.path.join(folder, name), "w", encoding="utf-8") as f:
        json.dump(data, f, indent=1)


# ------------------------------------------------------------ version 3: everything, incl. mod features
def chart_v3():
    notes, bombs, walls, arcs, chains, basic, boost, custom_events = [], [], [], [], [], [], [], []
    fake_notes, fake_walls = [], []

    def n(b, x, y, c, d, a=0, **cd):
        o = {"b": b, "x": x, "y": y, "c": c, "d": d, "a": a}
        if cd:
            o["customData"] = cd
        notes.append(o)

    def wall(b, d, x, y, w, h, **cd):
        o = {"b": b, "d": d, "x": x, "y": y, "w": w, "h": h}
        if cd:
            o["customData"] = cd
        walls.append(o)

    def event(b, t, data):
        custom_events.append({"b": b, "t": t, "d": data})

    # 1  (beat 4) all nine cut directions
    for i, d in enumerate([1, 0, 2, 3, 4, 5, 6, 7, 8]):
        c = i % 2
        n(4 + i, 1 if c == 0 else 2, 0 if d in (1, 6, 7) else 1, c, d)
    # 2  (16) free angles, precise angles and positions, both colours at once
    for i, a in enumerate([15, 30, -30, -15]):
        n(16 + i, i % 2 + 1, 1, i % 2, 1, a)
    n(20, 1, 0, 0, 1045)
    n(21, 2000, 1500, 1, 1315)
    n(22, 1, 1, 0, 8, coordinates=[-1.6, 0.4])
    n(23, 2, 1, 1, 8, coordinates=[0.6, 0.6])
    n(24, 0, 1, 0, 2)
    n(24, 3, 1, 1, 3)
    # 3  (26) bombs, one of them coloured
    for i in range(6):
        bombs.append({"b": 26 + i, "x": i % 4, "y": 2 if i % 2 else 0})
        n(26.5 + i, 1 + i % 2, 0, i % 2, 1)
    bombs.append({"b": 31, "x": 2, "y": 2, "customData": {"color": [0.2, 1.0, 0.3]}})
    # 4  (34) walls: full, crouch, free, precise, coloured, custom size and length
    wall(34, 2, 0, 0, 1, 5)
    wall(37, 2, 3, 0, 1, 5)
    wall(40, 2, 0, 2, 4, 3)
    wall(43, 1.5, 3, 1, 1, 2)
    wall(45, 1.5, 0, 0, 1500, 5, color=[0.2, 1.0, 0.4])
    wall(47, 1, 0, 0, 1, 1, coordinates=[1.2, 0], size=[0.8, 1.5, 6], color=[1.0, 0.8, 0.1])
    for i in range(6):
        n(34 + i * 2, 1 + i % 2, 0, i % 2, 1)
    # 5  (50) arcs: straight, bent clockwise and counter-clockwise, long control arms
    for i, mode in enumerate([0, 1, 2, 0]):
        b, c = 50 + i * 3, i % 2
        x = 1 + c
        n(b, x, 0, c, 1)
        n(b + 2, x if mode else (0 if c == 0 else 3), 0 if mode else 2, c, 0)
        arcs.append({"c": c, "b": b, "x": x, "y": 0, "d": 1, "mu": 1.0 + i * 0.3, "tb": b + 2,
                     "tx": x if mode else (0 if c == 0 else 3), "ty": 0 if mode else 2, "tc": 0, "tmu": 1.0, "m": mode})
    # 6  (62) chains: straight, curved, squished, coloured
    for i, (tx, ty, squish) in enumerate([(1, 0, 1.0), (3, 0, 1.0), (1, 0, 0.6), (2, 0, 1.0)]):
        b, c = 62 + i * 3, i % 2
        n(b, 1 + c, 2, c, 1)
        o = {"c": c, "b": b, "x": 1 + c, "y": 2, "d": 1, "tb": b + 0.5, "tx": tx, "ty": ty, "sc": 4 + i, "s": squish}
        if i == 3:
            o["customData"] = {"color": [1.0, 0.5, 0.0]}
            notes[-1]["customData"] = {"color": [1.0, 0.5, 0.0]}
        chains.append(o)
    # 7  (74) tempo change inside the song
    for i in range(12):
        n(74 + i, 1 + i % 2, 0, i % 2, 1)
    # 8  (88) Chroma: own colours, no debris
    for i, col in enumerate([[0, 1, 0], [1, 0, 1], [1, 1, 0], [0, 1, 1], [1, 1, 1], [1, 0.5, 0]]):
        n(88 + i, 1 + i % 2, 0, i % 2, 1, color=col, disableDebris=i >= 4)
    wall(95, 2, 0, 0, 1, 3, color=[0.6, 0.2, 1.0])
    n(96, 1, 0, 0, 1)
    n(98, 1, 0, 0, 0)
    arcs.append({"c": 0, "b": 96, "x": 1, "y": 0, "d": 1, "mu": 1, "tb": 98, "tx": 1, "ty": 0, "tc": 0, "tmu": 1, "m": 1,
                 "customData": {"color": [0.3, 1.0, 0.3]}})
    # 9  (100) Noodle object settings
    n(100, 1, 0, 0, 1, worldRotation=[0, 12, 0])
    n(101, 2, 0, 1, 1, localRotation=[0, 0, 30])
    n(102, 1, 0, 0, 1, scale=[1.5, 1.5, 1.5])
    n(103, 2, 0, 1, 1, noteJumpMovementSpeed=8)
    n(104, 1, 0, 0, 1, noteJumpStartBeatOffset=1.0)
    n(105, 2, 0, 1, 1, flip=[0, 0])
    n(106, 1, 0, 0, 1, disableNoteLook=True, disableNoteGravity=True)
    n(107, 2, 0, 1, 0, disableBadCutDirection=True)
    n(108, 1, 0, 0, 1, disableBadCutSpeed=True)
    n(109, 2, 0, 1, 1, disableBadCutSaberType=True)
    n(110, 1, 0, 0, 1, link="pair")
    n(110, 2, 0, 1, 1, link="pair")
    n(111, 0, 1, 0, 1, uninteractable=True)
    fake_notes.append({"b": 111, "x": 3, "y": 1, "c": 1, "d": 1, "a": 0})
    n(112, 1, 0, 0, 1)
    fake_walls.append({"b": 112, "d": 3, "x": 0, "y": 0, "w": 1, "h": 4, "customData": {"coordinates": [-4, 0], "color": [0, 0.8, 1]}})
    # 10  (116) animations on tracks
    for i, track in enumerate(["move", "grow", "fade", "spin", "turn", "path", "child", "ghost"]):
        b = 118 + i * 2
        n(b, 1 + i % 2, 0, i % 2, 1, track=track)
        n(b + 1, 2 - i % 2, 0, (i + 1) % 2, 1, track=track)
    event(114, "AnimateTrack", {"track": "move", "duration": 6, "offsetPosition": [[-2, 0, 0, 0], [2, 1, 0, 0.5, "easeInOutSine"], [0, 0, 0, 1, "easeOutBounce"]]})
    event(116, "AnimateTrack", {"track": "grow", "duration": 6, "scale": "pulse", "repeat": 1})
    event(118, "AssignPathAnimation", {"track": "fade", "dissolve": [[0, 0], [1, 0.35]], "dissolveArrow": [[0, 0], [1, 0.45]]})
    event(120, "AssignPathAnimation", {"track": "spin", "localRotation": [[0, 0, 360, 0], [0, 0, 0, 0.45, "easeOutCubic"]]})
    event(122, "AssignPathAnimation", {"track": "turn", "offsetWorldRotation": [[0, 25, 0, 0], [0, 0, 0, 0.5, "easeOutQuad"]]})
    event(124, "AssignPathAnimation", {"track": "path", "definitePosition": [[-3, 3, 20, 0], [2, 2, 10, 0.25, "splineCatmullRom"], [0, 0, 0, 0.5, "splineCatmullRom"], [0, 0, -6, 1, "splineCatmullRom"]]})
    event(115, "AssignTrackParent", {"parentTrack": "parent", "childrenTracks": ["child"]})
    event(128, "AnimateTrack", {"track": "parent", "duration": 4, "offsetPosition": [[0, 0, 0, 0], [0, 1.5, 0, 0.5], [0, 0, 0, 1]]})
    event(132, "AnimateTrack", {"track": "ghost", "duration": 4, "interactable": [[0, 0]], "dissolve": [[0.35, 0]]})
    # 11  (136) the player rides a track
    event(115, "AssignPlayerToTrack", {"track": "ride"})
    event(136, "AnimateTrack", {"track": "ride", "duration": 8, "offsetPosition": [[0, 0, 0, 0], [0, 0.8, 0, 0.5, "easeInOutQuad"], [0, 0, 0, 1, "easeInOutQuad"]]})
    for i in range(8):
        n(136 + i, 1 + i % 2, 1, i % 2, 1)
    # 12  (146) geometry from the map, animated
    event(146, "AnimateTrack", {"track": "gate", "duration": 16, "rotation": [[0, 0, 0, 0], [0, 0, 360, 1]], "scale": [[1, 1, 1, 0], [2, 2, 2, 0.5], [1, 1, 1, 1]]})
    for i in range(16):
        n(146 + i, 1 + i % 2, 0, i % 2, 1)
    # fog of the whole stage
    event(150, "AnimateComponent", {"track": "fog", "duration": 8, "BloomFogEnvironment": {"attenuation": [[0.002, 0], [0.008, 0.5], [0.002, 1]]}})

    # lights for the whole chart: every lane, every value, boost, rings, lasers, Chroma colours
    for i, b in enumerate(range(4, 164, 1)):
        lane = i % 5
        value = 1 + (i % 12)
        o = {"b": b, "et": lane, "i": value, "f": 1.0}
        if 88 <= b < 100:
            o["customData"] = {"color": [random.random(), random.random(), random.random()], "easing": "easeInOutSine", "lerpType": "HSV"}
        basic.append(o)
        if b % 4 == 0:
            basic.append({"b": b, "et": 8, "i": 0, "f": 1, "customData": {"rotation": 45, "step": 3, "speed": 2, "direction": (b // 4) % 2}})
        if b % 8 == 0:
            basic.append({"b": b, "et": 9, "i": 0, "f": 1, "customData": {"step": 3, "speed": 1}})
            basic.append({"b": b, "et": 12, "i": 1 + b % 7, "f": 1})
            basic.append({"b": b, "et": 13, "i": 1 + b % 5, "f": 1, "customData": {"speed": 3.5, "lockRotation": True, "direction": 1}})
    for b in range(34, 160, 16):
        boost.append({"b": b, "o": True})
        boost.append({"b": b + 8, "o": False})
    spins = [{"b": b, "g": b // 4 % 5, "e": [{"f": {"f": 1, "p": 1, "t": 0, "r": 0}, "w": 1, "d": 1, "s": 30, "t": 1, "b": 0, "a": b // 4 % 2, "r": 0,
                                        "l": [{"b": 0, "p": 0, "e": 0, "r": (b * 17) % 90 - 45, "o": 0, "l": 0}]}]} for b in range(4, 164, 4)]
    moves = [{"b": b, "g": b // 8 % 5, "e": [{"f": {"f": 1, "p": 1, "t": 0, "r": 0}, "w": 1, "d": 1, "s": 0, "t": 1, "b": 0, "a": 0, "r": 0,
                                        "l": [{"b": 0, "p": 0, "e": 0, "t": 3.0 if b % 16 else -3.0}]}]} for b in range(8, 160, 8)]

    geometry = [
        {"geometry": {"type": "Cube", "material": {"shader": "OpaqueLight", "color": [0.2, 0.9, 1.0, 1.0]}}, "position": [-4, 2, 12], "scale": [0.3, 3, 0.3], "track": "gate"},
        {"geometry": {"type": "Cube", "material": "glow"}, "position": [4, 2, 12], "scale": [0.3, 3, 0.3], "track": "gate"},
    ]
    for i, kind in enumerate(["Sphere", "Capsule", "Cylinder", "Plane", "Quad", "Triangle"]):
        geometry.append({"geometry": {"type": kind, "material": "glow"}, "position": [-6 + i * 2.4, 6, 24],
                         "rotation": [0, 0, 15 * i], "scale": [0.1, 0.1, 0.1] if kind == "Plane" else [0.8, 0.8, 0.8]})

    notes.sort(key=lambda o: o["b"])
    return {
        "version": "3.3.0",
        "bpmEvents": [{"b": 0, "m": 120}, {"b": 74, "m": 150}, {"b": 86, "m": 120}],
        "rotationEvents": [],
        "colorNotes": notes, "bombNotes": bombs, "obstacles": walls, "sliders": arcs, "burstSliders": chains,
        "basicBeatmapEvents": basic, "colorBoostBeatmapEvents": boost, "waypoints": [{"b": 8, "x": 1, "y": 0, "d": 0}],
        "lightRotationEventBoxGroups": spins, "lightTranslationEventBoxGroups": moves,
        "vfxEventBoxGroups": [{"b": b, "g": 0, "e": [{"f": {"f": 1, "p": 1, "t": 0, "r": 0}, "w": 0, "d": 1, "s": 0, "t": 1, "b": 0, "i": 0, "l": [i]}]}
                              for i, b in enumerate(range(16, 160, 16))],
        "_fxEventsCollection": {"_fl": [{"b": 0, "p": 0, "i": 0, "v": (i % 3) * 0.6} for i in range(9)], "_il": []},
        "useNormalEventsAsCompatibleEvents": True,
        "customData": {"fakeColorNotes": fake_notes, "fakeObstacles": fake_walls, "environment": geometry,
                       "materials": {"glow": {"shader": "OpaqueLight", "color": [1.0, 0.3, 0.8, 1.0]}},
                       "pointDefinitions": {"pulse": [[1, 1, 1, 0], [2, 2, 2, 0.5, "easeOutElastic"], [1, 1, 1, 1, "easeInBack"]]},
                       "customEvents": sorted(custom_events, key=lambda e: e["b"])},
    }


# ------------------------------------------------------------ version 2: the old spelling of everything
def chart_v2(rotate=False):
    notes, walls, sliders, events, custom_events = [], [], [], [], []

    def n(b, x, y, t, d, **cd):
        o = {"_time": b, "_lineIndex": x, "_lineLayer": y, "_type": t, "_cutDirection": d}
        if cd:
            o["_customData"] = cd
        notes.append(o)

    for i, d in enumerate([1, 0, 2, 3, 4, 5, 6, 7, 8]):
        n(4 + i, 1 + i % 2, 0 if d in (1, 6, 7) else 1, i % 2, d)
    n(15, 1, 2, 3, 8)
    n(15, 2, 2, 3, 8)
    n(16, 1, 0, 0, 1, _color=[0.2, 1, 0.2])
    n(17, 2, 0, 1, 1, _position=[0.8, 0.5])
    n(18, 1, 0, 0, 1, _cutDirection=30)
    n(19, 2000, 0, 1, 1225)
    n(20, 1, 0, 0, 1, _fake=True)
    n(21, 2, 0, 1, 1, _interactable=False)
    n(22, 1, 0, 0, 1, _track="old", _noteJumpMovementSpeed=9, _noteJumpStartBeatOffset=0.5)
    n(24, 2, 0, 1, 1, _track="old", _rotation=[0, -10, 0], _localRotation=[0, 0, -20], _disableNoteLook=True)
    for i in range(20):
        n(26 + i, 1 + i % 2, 0, i % 2, 1, **({"_track": "old"} if i % 4 == 0 else {}))
    # walls: full, crouch, free, and the precise "Mapping Extensions" types
    walls += [{"_type": 0, "_time": 26, "_duration": 2, "_lineIndex": 0, "_width": 1},
              {"_type": 1, "_time": 30, "_duration": 2, "_lineIndex": 0, "_width": 4},
              {"_type": 2, "_time": 34, "_duration": 1, "_lineIndex": 3, "_width": 1, "_lineLayer": 1, "_height": 2},
              {"_type": 1600, "_time": 37, "_duration": 1, "_lineIndex": 0, "_width": 1400},
              {"_type": 4001 + 400 * 1000 + 200, "_time": 40, "_duration": 1, "_lineIndex": 3, "_width": 1},
              {"_type": 0, "_time": 43, "_duration": 1, "_lineIndex": 0, "_width": 1,
               "_customData": {"_position": [-2.5, 0], "_scale": [0.5, 4], "_color": [1, 0.9, 0]}}]
    sliders.append({"_colorType": 0, "_headTime": 26, "_headLineIndex": 1, "_headLineLayer": 0, "_headCutDirection": 1,
                    "_headControlPointLengthMultiplier": 1, "_tailTime": 28, "_tailLineIndex": 1, "_tailLineLayer": 0,
                    "_tailCutDirection": 1, "_tailControlPointLengthMultiplier": 1, "_sliderMidAnchorMode": 0})
    for b in range(4, 48):
        events.append({"_time": b, "_type": b % 5, "_value": 1 + b % 12, "_floatValue": 1.0})
        if b % 4 == 0:
            events.append({"_time": b, "_type": 8, "_value": 0, "_customData": {"_rotation": 30, "_step": 2, "_direction": 0}})
            events.append({"_time": b, "_type": 9, "_value": 0})
            events.append({"_time": b, "_type": 12, "_value": 3, "_customData": {"_preciseSpeed": 4.5}})
    events += [{"_time": 16, "_type": 5, "_value": 1}, {"_time": 24, "_type": 5, "_value": 0}, {"_time": 30, "_type": 100, "_value": 0, "_floatValue": 140},
               {"_time": 40, "_type": 100, "_value": 0, "_floatValue": 120}]
    if rotate:  # 90 / 360 degree charts
        for i, value in enumerate([3, 4, 3, 4, 2, 5, 1, 6]):
            events.append({"_time": 6 + i * 5, "_type": 14 if i % 2 else 15, "_value": value})
    custom_events.append({"_time": 20, "_type": "AnimateTrack", "_data": {"_track": "old", "_duration": 8, "_scale": [[1, 1, 1, 0], [1.6, 1.6, 1.6, 0.5], [1, 1, 1, 1]]}})
    custom_events.append({"_time": 30, "_type": "AssignPathAnimation", "_data": {"_track": "old", "_position": [[0, 3, 0, 0], [0, 0, 0, 0.4, "easeOutQuad"]], "_dissolve": [[0, 0], [1, 0.25]]}})
    custom_events.append({"_time": 4, "_type": "AssignFogTrack", "_data": {"_track": "fog"}})
    custom_events.append({"_time": 8, "_type": "AnimateTrack", "_data": {"_track": "fog", "_duration": 8, "_attenuation": [[0.002, 0], [0.006, 0.5], [0.002, 1]]}})
    events.sort(key=lambda o: o["_time"])
    return {"_version": "2.6.0", "_notes": notes, "_obstacles": walls, "_sliders": sliders, "_events": events,
            "_waypoints": [], "_customData": {"_customEvents": custom_events,
            "_environment": [{"_geometry": {"_type": "Cube", "_material": {"_shader": "OpaqueLight", "_color": [1, 0.6, 0.1, 1]}},
                              "_position": [-8, 3, 30], "_scale": [0.4, 4, 0.4]}]}}


def simple_v3(rotations=False, one=False, arrows=True):
    out = {"version": "3.0.0", "colorNotes": [], "bombNotes": [], "obstacles": [], "sliders": [], "burstSliders": [],
           "basicBeatmapEvents": [{"b": b, "et": b % 5, "i": 1 + b % 12, "f": 1} for b in range(4, 40)]}
    for i in range(32):
        out["colorNotes"].append({"b": 4 + i, "x": 1 + i % 2, "y": 0, "c": 1 if one else i % 2, "d": (1 if i % 2 else 0) if arrows else 8, "a": 0})
    if rotations:
        out["rotationEvents"] = [{"b": 6 + i * 4, "e": i % 2, "r": 45 if i < 4 else 30} for i in range(8)]
    return out


def lightshow_only():
    return {"version": "3.0.0", "colorNotes": [], "bombNotes": [], "obstacles": [],
            "basicBeatmapEvents": [{"b": b / 2.0, "et": b % 5, "i": 1 + b % 12, "f": 1} for b in range(4, 120)]}


def build_a():
    folder = os.path.join(ROOT, "zz_testmap_a")
    os.makedirs(folder, exist_ok=True)
    tempo = [(74, 150), (86, 120)]
    length = make_music(os.path.join(folder, "song.wav"), 170, tempo)
    make_cover(os.path.join(folder, "cover.png"), (255, 30, 70), (20, 120, 255))
    charts = {"v3_all.dat": chart_v3(), "v2_all.dat": chart_v2(), "v2_90.dat": chart_v2(True), "v3_360.dat": simple_v3(True),
              "v3_one.dat": simple_v3(one=True), "v3_noarrows.dat": simple_v3(arrows=False), "v3_lightshow.dat": lightshow_only()}
    for name, data in charts.items():
        save(folder, name, data)

    def diff(name, rank, file, njs, offset=0.0, custom=None):
        d = {"_difficulty": name, "_difficultyRank": rank, "_beatmapFilename": file, "_noteJumpMovementSpeed": njs,
             "_noteJumpStartBeatOffset": offset, "_beatmapColorSchemeIdx": 0, "_environmentNameIdx": 0}
        if custom:
            d["_customData"] = custom
        return d

    def mode(name, diffs):
        return {"_beatmapCharacteristicName": name, "_difficultyBeatmaps": diffs}

    colour = lambda r, g, b: {"r": r, "g": g, "b": b, "a": 1}
    save(folder, "Info.dat", {
        "_version": "2.1.0", "_songName": "TESTMAP A", "_songSubName": "v2 + v3", "_songAuthorName": "Lumen Slash", "_levelAuthorName": "Testmap",
        "_beatsPerMinute": 120, "_songTimeOffset": 0, "_shuffle": 0, "_shufflePeriod": 0.5, "_previewStartTime": 2, "_previewDuration": 10,
        "_songFilename": "song.wav", "_coverImageFilename": "cover.png", "_environmentName": "DefaultEnvironment", "_environmentNames": ["DefaultEnvironment"],
        "_colorSchemes": [{"useOverride": True, "colorScheme": {"colorSchemeId": "test", "saberAColor": colour(1, 0.15, 0.3), "saberBColor": colour(0.1, 0.6, 1),
            "environmentColor0": colour(1, 0.2, 0.5), "environmentColor1": colour(0.1, 0.7, 1), "obstaclesColor": colour(1, 0.1, 0.2),
            "environmentColor0Boost": colour(1, 0.7, 0.1), "environmentColor1Boost": colour(0.4, 1, 0.3)}}],
        "_difficultyBeatmapSets": [
            mode("Standard", [diff("Expert", 7, "v2_all.dat", 14, custom={"_difficultyLabel": "Format v2 - everything",
                 "_requirements": ["Noodle Extensions", "Chroma", "Mapping Extensions"], "_obstacleColor": {"r": 1, "g": 0.3, "b": 0.1}}),
                              diff("ExpertPlus", 9, "v3_all.dat", 16, custom={"_difficultyLabel": "Format v3 - everything", "_requirements": ["Noodle Extensions", "Chroma"]})]),
            mode("OneSaber", [diff("Hard", 5, "v3_one.dat", 12)]),
            mode("NoArrows", [diff("Hard", 5, "v3_noarrows.dat", 12)]),
            mode("90Degree", [diff("Hard", 5, "v2_90.dat", 12)]),
            mode("360Degree", [diff("Hard", 5, "v3_360.dat", 12)]),
            mode("Lightshow", [diff("Easy", 1, "v3_lightshow.dat", 10)])]})
    meta(folder, "zz_testmap_a", "TESTMAP A - everything (v2 + v3)", length, ["Expert", "ExpertPlus", "Hard", "Easy"])
    return length


def meta(folder, key, name, length, diffs):
    save(folder, "meta.json", {"key": key, "name": name, "artist": "Lumen Slash", "mapper": "Testmap", "bpm": 120, "duration": length,
                               "url": "", "preview": "", "diffs": diffs, "details": [], "mods": [], "description": "Testmap with every map feature"})


# ------------------------------------------------------------ version 4
def build_b():
    folder = os.path.join(ROOT, "zz_testmap_b")
    os.makedirs(folder, exist_ok=True)
    beats = 100
    tempo = [(60, 140)]
    length = make_music(os.path.join(folder, "song.wav"), beats, tempo)
    make_cover(os.path.join(folder, "cover.png"), (40, 255, 120), (120, 40, 255))

    notes, data, bombs, bomb_data, walls, wall_data, arcs, arc_data, chains, chain_data = [], [], [], [], [], [], [], [], [], []

    def note(b, x, y, c, d, r=0, a=0):
        data.append({"x": x, "y": y, "c": c, "d": d, "a": a})
        notes.append({"b": b, "r": r, "i": len(data) - 1})
        return len(data) - 1

    for i, d in enumerate([1, 0, 2, 3, 4, 5, 6, 7, 8]):
        note(4 + i, 1 + i % 2, 0 if d in (1, 6, 7) else 1, i % 2, d)
    # lane rotation on every object: the track turns
    for i in range(20):
        lane = [0, 15, 30, 45, 30, 15, 0, -15, -30, -15][i // 2 % 10]
        note(16 + i, 1 + i % 2, 0, i % 2, 1, lane)
        if i % 5 == 4:
            bomb_data.append({"x": 0, "y": 2})
            bombs.append({"b": 16 + i, "r": lane, "i": len(bomb_data) - 1})
    for i, (x, y, w, h) in enumerate([(0, 0, 1, 5), (0, 2, 4, 3), (3, 0, 1, 3)]):
        wall_data.append({"d": 2, "x": x, "y": y, "w": w, "h": h})
        walls.append({"b": 38 + i * 3, "r": 0, "i": i})
        note(38 + i * 3, 1 + i % 2, 0, i % 2, 1)
    for i in range(3):  # arcs and chains refer to the note data
        b, c = 48 + i * 4, i % 2
        head = note(b, 1 + c, 0, c, 1)
        tail = note(b + 2, 1 + c, 0 if i else 2, c, 0)
        arc_data.append({"m": 1, "tm": 1, "a": i})
        arcs.append({"hb": b, "tb": b + 2, "hr": 0, "tr": 0, "hi": head, "ti": tail, "ai": i})
        link = note(b + 3, 2 - c, 2, 1 - c, 1)
        chain_data.append({"tx": 2 - c, "ty": 0, "c": 4 + i, "s": 1})
        chains.append({"hb": b + 3, "tb": b + 3.5, "hr": 0, "tr": 0, "i": link, "ci": i})
    for i in range(36):  # speed changes and a tempo change
        note(62 + i, 1 + i % 2, 0, i % 2, 1)

    njs_data = [{"p": 0, "e": -1, "d": 0}, {"p": 0, "e": 0, "d": 6}, {"p": 1, "e": 0, "d": 0}, {"p": 0, "e": 3, "d": -6}, {"p": 0, "e": 29, "d": 4}, {"p": 0, "e": 24, "d": 0}]
    njs = [{"b": b, "i": i} for i, b in enumerate([4, 66, 70, 76, 84, 92])]
    save(folder, "beatmap.dat", {"version": "4.1.0", "colorNotes": notes, "colorNotesData": data, "bombNotes": bombs, "bombNotesData": bomb_data,
                                 "obstacles": walls, "obstaclesData": wall_data, "arcs": arcs, "arcsData": arc_data, "chains": chains, "chainsData": chain_data,
                                 "spawnRotations": [], "spawnRotationsData": [], "njsEvents": njs, "njsEventData": njs_data})

    # lightshow 4.0: only grouped lights (with strobe), boost, ring and laser signals
    color_events = [{"p": 0, "e": -1, "c": 0, "b": 1, "f": 0, "sb": 0, "sf": 0}, {"p": 0, "e": -1, "c": 1, "b": 1, "f": 0, "sb": 0, "sf": 0},
                    {"p": 0, "e": 0, "c": 2, "b": 1, "f": 0, "sb": 0, "sf": 0}, {"p": 0, "e": -1, "c": 0, "b": 1, "f": 4, "sb": 0, "sf": 0},
                    {"p": 0, "e": -1, "c": 1, "b": 0, "f": 0, "sb": 0, "sf": 0}]
    groups = []
    for b in range(4, beats):
        groups.append({"b": b, "g": b % 5, "t": 1, "e": [{"f": 0, "e": 0, "l": [{"b": 0, "i": [0, 1, 0, 2, 3, 1, 4][b % 7]}]}]})
        if b % 4 == 0:
            groups.append({"b": b, "g": b // 4 % 5, "t": 2, "e": [{"f": 0, "e": 0, "l": [{"b": 0, "i": b // 4 % 2}]}]})
            groups.append({"b": b, "g": b // 4 % 5, "t": 3, "e": [{"f": 0, "e": 0, "l": [{"b": 0, "i": b // 4 % 2}]}]})
        if b % 8 == 0:
            groups.append({"b": b, "g": 0, "t": 4, "e": [{"f": 0, "e": 0, "l": [{"b": 0, "i": b // 8 % 3}]}]})
    save(folder, "lightshow.dat", {
        "version": "4.0.0",
        "basicEvents": [{"b": b, "i": (b // 4) % 3} for b in range(4, beats, 4)], "basicEventsData": [{"t": 8, "i": 0, "f": 1}, {"t": 9, "i": 0, "f": 1}, {"t": 12, "i": 4, "f": 1}],
        "colorBoostEvents": [{"b": 24, "i": 0}, {"b": 40, "i": 1}], "colorBoostEventsData": [{"b": 1}, {"b": 0}],
        "waypoints": [], "waypointsData": [], "basicEventTypesWithKeywords": {"d": []}, "eventBoxGroups": groups,
        "indexFilters": [{"f": 1, "p": 1, "t": 0, "r": 0, "c": 0, "n": 0, "s": 0, "l": 0, "d": 0}],
        "lightColorEventBoxes": [{"w": 1, "d": 1, "s": 0, "t": 1, "b": 0, "e": 0}], "lightColorEvents": color_events,
        "lightRotationEventBoxes": [{"w": 1, "d": 1, "s": 40, "t": 1, "b": 0, "e": 0, "a": 0, "f": 0}],
        "lightRotationEvents": [{"p": 0, "e": 0, "r": 40, "d": 0, "l": 0}, {"p": 0, "e": 0, "r": -40, "d": 0, "l": 0}],
        "lightTranslationEventBoxes": [{"w": 1, "d": 1, "s": 0, "t": 1, "b": 0, "e": 0, "a": 0, "f": 0}],
        "lightTranslationEvents": [{"p": 0, "e": 0, "t": 2.5}, {"p": 0, "e": 0, "t": -2.5}],
        "fxEventBoxes": [{"w": 0, "d": 1, "s": 0, "t": 1, "b": 0, "e": 0}], "floatFxEvents": [{"p": 0, "e": 0, "v": 0}, {"p": 0, "e": 0, "v": 0.7}, {"p": 0, "e": 0, "v": 1.4}],
        "useNormalEventsAsCompatibleEvents": True})

    samples = int(length * RATE)
    split = int(seconds(60, tempo) * RATE)
    save(folder, "BPMInfo.dat", {"version": "4.0.0", "songChecksum": "", "songSampleCount": samples, "songFrequency": RATE,
                                 "bpmData": [{"si": 0, "ei": split, "sb": 0, "eb": 60},
                                             {"si": split, "ei": samples, "sb": 60, "eb": 60 + (samples - split) / RATE * 140 / 60}],
                                 "lufsData": [{"si": 0, "ei": samples, "l": -14}]})
    save(folder, "Info.dat", {
        "version": "4.0.1", "song": {"title": "TESTMAP B", "subTitle": "v4", "author": "Lumen Slash"},
        "audio": {"songFilename": "song.wav", "songDuration": length, "audioDataFilename": "BPMInfo.dat", "bpm": 120, "lufs": -14,
                  "previewStartTime": 2, "previewDuration": 10},
        "songPreviewFilename": "song.wav", "coverImageFilename": "cover.png", "environmentNames": ["WeaveEnvironment"],
        "colorSchemes": [{"useOverride": True, "colorSchemeName": "test", "saberAColor": "FF9900FF", "saberBColor": "AA33FFFF", "obstaclesColor": "22FF88FF",
                          "environmentColor0": "FF9900FF", "environmentColor1": "AA33FFFF", "environmentColor0Boost": "FFFF33FF", "environmentColor1Boost": "33FFFFFF"}],
        "difficultyBeatmaps": [{"characteristic": "Standard", "difficulty": "Hard", "beatmapAuthors": {"mappers": ["Testmap"], "lighters": ["Testmap"]},
                                "environmentNameIdx": 0, "beatmapColorSchemeIdx": 0, "noteJumpMovementSpeed": 14, "noteJumpStartBeatOffset": 0,
                                "beatmapDataFilename": "beatmap.dat", "lightshowDataFilename": "lightshow.dat"}]})
    meta(folder, "zz_testmap_b", "TESTMAP B - everything (v4)", length, ["Hard"])
    return length


if __name__ == "__main__":
    print("A %.0f s" % build_a())
    print("B %.0f s" % build_b())
