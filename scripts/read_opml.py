#!/usr/bin/env python3
"""Validate and stream an OPML file up to 5 MiB to stdout."""

import os
import sys

MAX_OPML_BYTES = 5 * 1024 * 1024


def main() -> int:
    if len(sys.argv) < 2 or not sys.argv[1]:
        sys.stderr.write("Missing file path\n")
        return 1
    path = sys.argv[1]
    if not os.path.exists(path):
        sys.stderr.write("File not found\n")
        return 1
    if os.path.isdir(path):
        sys.stderr.write("Selected path is a directory\n")
        return 2
    if not os.path.isfile(path):
        sys.stderr.write("Selected path is not a regular file\n")
        return 3
    if os.path.getsize(path) > MAX_OPML_BYTES:
        sys.stderr.write("File exceeds 5 MiB limit\n")
        return 4
    with open(path, "rb") as f:
        sys.stdout.buffer.write(f.read())
    return 0


if __name__ == "__main__":
    sys.exit(main())
