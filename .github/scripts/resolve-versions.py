#!/usr/bin/env python3
"""Decide which TastyIgniter releases need an image build, and their tags.

Reads stable versions of tastyigniter/tastyigniter from Packagist, compares
them with the tags already on Docker Hub, and prints a GitHub Actions matrix:

  {"include": [{"version": "4.6.1", "tags": "4.6.1,4.6,4,latest"}, ...]}

Moving tags (4.6, 4, latest) are attached only to the newest release they
cover, so an older build never takes them over.

Environment:
  IMAGE          Docker Hub repo, e.g. tastyigniter/tastyigniter
  MIN_VERSION    oldest release line to build, e.g. 4.0.0
  FORCE_VERSION  build this version even if its tag exists (manual dispatch)
  REBUILD_ALL    "true" to rebuild every version >= MIN_VERSION (base-image fixes)
"""

import json
import os
import re
import sys
import urllib.error
import urllib.request

STABLE = re.compile(r"^v?(\d+)\.(\d+)\.(\d+)$")


def fetch_json(url):
    req = urllib.request.Request(url, headers={"User-Agent": "tastyigniter-docker-ci"})
    with urllib.request.urlopen(req, timeout=30) as resp:
        return json.load(resp)


def parse(version):
    m = STABLE.match(version)
    return tuple(int(p) for p in m.groups()) if m else None


def packagist_versions():
    data = fetch_json("https://repo.packagist.org/p2/tastyigniter/tastyigniter.json")
    out = set()
    for entry in data["packages"]["tastyigniter/tastyigniter"]:
        v = parse(entry["version"])
        if v:
            out.add(v)
    return sorted(out)


def existing_tags(image):
    tags, url = set(), f"https://hub.docker.com/v2/repositories/{image}/tags?page_size=100"
    try:
        while url:
            page = fetch_json(url)
            tags.update(t["name"] for t in page.get("results", []))
            url = page.get("next")
    except urllib.error.HTTPError as e:
        if e.code != 404:
            raise
    return tags


def fmt(v):
    return ".".join(str(p) for p in v)


def main():
    image = os.environ["IMAGE"]
    min_version = parse(os.environ.get("MIN_VERSION", "4.0.0"))
    force = os.environ.get("FORCE_VERSION", "").strip().lstrip("v")
    rebuild_all = os.environ.get("REBUILD_ALL", "false").lower() == "true"

    versions = [v for v in packagist_versions() if v >= min_version]
    if not versions:
        print(json.dumps({"include": []}))
        return

    newest = versions[-1]
    newest_minor = {}
    newest_major = {}
    for v in versions:
        newest_minor[v[:2]] = max(newest_minor.get(v[:2], v), v)
        newest_major[v[:1]] = max(newest_major.get(v[:1], v), v)

    have = existing_tags(image)
    include = []
    for v in versions:
        name = fmt(v)
        wanted = rebuild_all or name not in have or name == force
        if not wanted:
            continue
        tags = [name]
        if newest_minor[v[:2]] == v:
            tags.append(f"{v[0]}.{v[1]}")
        if newest_major[v[:1]] == v:
            tags.append(str(v[0]))
        if v == newest:
            tags.append("latest")
        include.append({"version": name, "tags": ",".join(tags)})

    if force and parse(force) and not any(i["version"] == force for i in include):
        sys.exit(f"FORCE_VERSION {force} is not a published stable release >= MIN_VERSION")

    print(json.dumps({"include": include}))


if __name__ == "__main__":
    main()
