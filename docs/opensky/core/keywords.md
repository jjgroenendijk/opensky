---
type: Engine
title: Keywords and actions reading
description: How OpenSky reads KYWD and AACT records and KWDA lists.
tags: [format, plugin, records, keywords, actions, formid]
---

# Keywords and actions reading

The layout of the records is on [the Skyrim page](../../skyrim/formats/keywords.md).

OpenSky treats the `EDID` and `CNAM` fields of `KYWD` and `AACT` as optional.

OpenSky trusts `KWDA`, not `KSIZ`: it reads every whole FormID in `KWDA` and ignores a
partial tail.
