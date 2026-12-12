# SteamVR's keyboard on the headset itself (SteamOS), the counterpart of tools/vr_keyboard.cs.
# The game copies this file to user:// and runs it with the headset's python3.
# Usage: vr_keyboard.py <result file> <game process id> <12 numbers: where the keyboard stands> <existing text, base64>
# Result file: line 1 = open | done | error: <why>, line 2 = the text, base64, line 3 = what SteamVR sent last.
import base64
import ctypes
import json
import os
import struct
import sys
import time

# IVROverlay function tables (openvr_capi.h): position of the entries in the versions of the interface
ENTRIES = ("create", "destroy", "poll", "show", "hide", "place")
TABLES = {
    "IVROverlay_029": (1, 3, 49, 77, 79, 80),
    "IVROverlay_028": (1, 3, 48, 75, 77, 78),
    "IVROverlay_027": (1, 2, 46, 73, 75, 76),
}

APPLICATION_OVERLAY = 2
IDLE_SECONDS = 20  # without a key the keyboard closes by itself
KEYBOARD_CLOSED, KEYBOARD_CHAR_INPUT, KEYBOARD_DONE = 1200, 1201, 1202
EVENT_DATA = 12  # VREvent_t is packed to 4 bytes on Linux


def report(path, status, text="", trace=()):
    with open(path + ".new", "w") as f:
        f.write(status + "\n" + base64.b64encode(text.encode()).decode() + "\n" + " ".join(trace[-8:]))
    os.replace(path + ".new", path)
    with open(path + ".log", "a") as f:
        f.write(time.strftime("%Y-%m-%dT%H:%M:%S ") + status + " " + " ".join(trace[-1:]) + "\n")


def libraries():
    found = ["/opt/steamvr/bin/linuxarm64/libopenvr_api.so", "/usr/lib/libopenvr_api.so"]
    try:
        with open(os.path.expanduser("~/.config/openvr/openvrpaths.vrpath")) as f:
            found += [os.path.join(r, "bin/linuxarm64/libopenvr_api.so") for r in json.load(f)["runtime"]]
    except (OSError, ValueError, KeyError):
        pass
    return found + ["libopenvr_api.so"]


def load():
    why = "not found"
    for name in libraries():
        try:
            return ctypes.CDLL(name)
        except OSError as e:
            if os.path.exists(name):
                why = str(e)
    raise RuntimeError("libopenvr_api.so: " + why)


def overlay_functions(vr):
    vr.VR_GetGenericInterface.restype = ctypes.c_void_p
    for version, positions in TABLES.items():
        error = ctypes.c_int(0)
        table = vr.VR_GetGenericInterface(("FnTable:" + version).encode(), ctypes.byref(error))
        if not table or error.value:
            continue
        pointers = ctypes.cast(table, ctypes.POINTER(ctypes.c_void_p))
        handle, text, i32, u32 = ctypes.c_uint64, ctypes.c_char_p, ctypes.c_int, ctypes.c_uint32
        kinds = (
            (i32, text, text, ctypes.POINTER(handle)),
            (i32, handle),
            (ctypes.c_bool, handle, ctypes.c_void_p, u32),
            (i32, handle, i32, i32, u32, text, u32, text, ctypes.c_uint64),
            (None,),
            (None, i32, ctypes.POINTER(ctypes.c_float)),
        )
        return {name: ctypes.CFUNCTYPE(*kind)(pointers[at]) for name, kind, at in zip(ENTRIES, kinds, positions)}
    raise RuntimeError("no IVROverlay interface")


def typed(text, event):
    """The text after a key event, and whether Enter was pressed."""
    keys = event[EVENT_DATA:EVENT_DATA + 8].split(b"\0")[0].decode("utf-8", "ignore")
    if keys.startswith("\x1b"):  # arrow keys
        return text, False
    entered = False
    for c in keys:
        if c == "\b":
            text = text[:-1]
        elif c in "\r\n":
            entered = True
        elif c >= " " and len(text) < 128:
            text += c
    return text, entered


def alive(pid):
    try:
        os.kill(pid, 0)
    except OSError:
        return False
    return True


def run(vr, path, parent, place, text):
    fn = overlay_functions(vr)
    overlay = ctypes.c_uint64(0)
    key = ("lumenslash.keyboard.%d" % os.getpid()).encode()
    result = fn["create"](key, b"Lumen Slash keyboard", ctypes.byref(overlay))
    if result:
        raise RuntimeError("create overlay %d" % result)
    trace = []  # shown in the game: the headset has no other way to see what happens here
    try:
        # flag 1 = minimal: no text box of its own, every key is sent to us, also backspace
        # flag 2 = modal: without it SteamVR on the headset closes the keyboard again after a key press
        result = fn["show"](overlay, 0, 0, 1 | 2, b"Search", 128, text.encode(), 0)
        if result:
            raise RuntimeError("show keyboard %d" % result)
        if place:
            fn["place"](1, (ctypes.c_float * 12)(*place))  # 1 = standing play space
        report(path, "open", text, trace)
        event = ctypes.create_string_buffer(256)
        until = time.monotonic() + IDLE_SECONDS  # counted from the last key
        stop = "%s.stop-%d" % (path, os.getpid())  # the game writes this to close the keyboard
        while time.monotonic() < until and alive(parent) and not os.path.exists(stop):
            ctypes.memset(event, 0, len(event))
            while fn["poll"](overlay, event, 64):
                kind = struct.unpack_from("<I", event.raw)[0]
                if kind != KEYBOARD_CHAR_INPUT:
                    trace.append(str(kind))
                    report(path, "open", text, trace)
                if kind == KEYBOARD_CHAR_INPUT:
                    trace.append("key:" + event.raw[EVENT_DATA:EVENT_DATA + 8].split(b"\0")[0].hex())
                    text, entered = typed(text, event.raw)
                    if entered:
                        report(path, "done", text, trace)
                        fn["hide"]()
                        return
                    report(path, "open", text, trace)
                    until = time.monotonic() + IDLE_SECONDS
                elif kind in (KEYBOARD_DONE, KEYBOARD_CLOSED):
                    report(path, "done", text, trace)
                    return
                ctypes.memset(event, 0, len(event))
            time.sleep(0.05)
        if os.path.exists(stop):
            os.remove(stop)
        else:
            trace.append("timeout")
            report(path, "done", text, trace)
        fn["hide"]()
    finally:
        fn["destroy"](overlay)


def main(args):
    path = args[0]
    try:
        parent = int(args[1])
        place = [float(n) for n in args[2].split(",")] if len(args) > 2 else []
        text = base64.b64decode(args[3]).decode() if len(args) > 3 else ""
        vr = load()
        error = ctypes.c_int(0)
        vr.VR_InitInternal(ctypes.byref(error), APPLICATION_OVERLAY)
        if error.value:
            raise RuntimeError("SteamVR init %d" % error.value)
        try:
            run(vr, path, parent, place if len(place) == 12 else [], text)
        finally:
            vr.VR_ShutdownInternal()
    except Exception as e:
        report(path, "error: %s %s" % (type(e).__name__, e))
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
