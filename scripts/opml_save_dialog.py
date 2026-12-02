#!/usr/bin/env python3
"""Open an XDG Desktop Portal SaveFile dialog for OPML export."""

import argparse
import os
import sys

import gi

gi.require_version("Gio", "2.0")
from gi.repository import Gio, GLib  # noqa: E402


def main() -> int:
    parser = argparse.ArgumentParser(add_help=False)
    parser.add_argument("--title", default="Save OPML file")
    parser.add_argument("--default-name", default="omarchy-rss-client.opml")
    parser.add_argument("--extensions", default="opml xml")
    args, _ = parser.parse_known_args()

    bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
    loop = GLib.MainLoop()
    uris: list[str] = []

    def on_response(_conn, _sender, _path, _iface, _sig, params):
        code, res = params.unpack()
        if code == 0:
            uris.extend(res.get("uris", []))
        loop.quit()

    token = f"omarchysave{os.getpid()}"
    sender = bus.get_unique_name()[1:].replace(".", "_")
    predicted = f"/org/freedesktop/portal/desktop/request/{sender}/{token}"
    bus.signal_subscribe(
        "org.freedesktop.portal.Desktop",
        "org.freedesktop.portal.Request",
        "Response",
        predicted,
        None,
        Gio.DBusSignalFlags.NONE,
        on_response,
    )

    exts = [e.lstrip(".").lower() for e in args.extensions.split()]
    patterns = [(0, f"*.{e}") for e in exts] + [(0, f"*.{e.upper()}") for e in exts]
    label = " ".join(f"*.{e}" for e in exts)
    filters = GLib.Variant("a(sa(us))", [(label, patterns)])
    options = {
        "handle_token": GLib.Variant("s", token),
        "current_name": GLib.Variant("s", args.default_name),
        "filters": filters,
        "current_filter": GLib.Variant("(sa(us))", (label, patterns)),
    }

    try:
        handle = bus.call_sync(
            "org.freedesktop.portal.Desktop",
            "/org/freedesktop/portal/desktop",
            "org.freedesktop.portal.FileChooser",
            "SaveFile",
            GLib.Variant("(ssa{sv})", ("", args.title, options)),
            None,
            Gio.DBusCallFlags.NONE,
            -1,
            None,
        ).unpack()[0]
        if handle != predicted:
            bus.signal_subscribe(
                "org.freedesktop.portal.Desktop",
                "org.freedesktop.portal.Request",
                "Response",
                handle,
                None,
                Gio.DBusSignalFlags.NONE,
                on_response,
            )
    except Exception:
        return 2

    GLib.timeout_add_seconds(600, loop.quit)
    loop.run()

    for uri in uris:
        print(GLib.filename_from_uri(uri)[0])
    return 0 if uris else 1


if __name__ == "__main__":
    sys.exit(main())
