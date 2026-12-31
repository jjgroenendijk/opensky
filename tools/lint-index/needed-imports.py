"""Lists the imports the compiler needs: one `FILE MODULE` line for each module of our own, and
Foundation, whose symbols a file uses.

Reads the index store that a build writes, through Xcode's libIndexStore. The list is the input
of `opensky-lint --replay` (docs/opensky/tools/opensky-lint.md).
Usage: needed-imports.py <DataStore> <repo>.
"""

import re
import sys

from index_store import (ROLE_DEFINITION, ROLE_REFERENCE, occurrences, open_store,
                         repository_records)

MODULE_KIND = 1  # indexstore.h: the module an import statement names


def module(path):
    match = re.match(r"src/(?:Sources|Tests)/([^/]+)/", path)
    return match and match.group(1)


def needed(records):
    """records: (path, occurrences) pairs. The sorted (path, module) pairs."""
    homes = {}
    used = set()
    for path, found in records:
        for roles, kind, usr, _, _ in found:
            if roles & ROLE_DEFINITION:
                homes[usr] = module(path)
            elif roles & ROLE_REFERENCE and kind != MODULE_KIND:
                used.add((path, usr))
    pairs = set()
    for path, usr in used:
        home = homes.get(usr) or ("Foundation" if "Foundation" in usr else None)
        if home and home != module(path):
            pairs.add((path, home))
    return sorted(pairs)


def main():
    opened = open_store(sys.argv[1])
    if not opened:
        sys.exit(f"[ERROR] cannot open the index store {sys.argv[1]}")
    lib, store = opened
    records = ((path, occurrences(lib, store, record))
               for path, record in repository_records(lib, store, sys.argv[2]))
    for path, home in needed(records):
        print(path, home)


if __name__ == "__main__":
    main()
