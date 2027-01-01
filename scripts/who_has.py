"""Which images contain a library, and where do they run? Answers it from the SBOMs, without opening an image.

Usage: who_has.py <library> <first repaired version> <SBOM files...>
What runs where comes from the configuration repository, in ../taskflow-config or in the folder that CONFIG names.
Name each SBOM file after the digest of its image.
"""

import json
import os
import re
import sys
from pathlib import Path

CONFIG = Path(os.getenv("CONFIG", "../taskflow-config"))


def parts(version: str) -> list[int]:
    """1.10.2 -> [1, 10, 2], so that 1.10 counts as newer than 1.9."""
    return [int(number) for number in re.findall(r"\d+", version)]


def environments() -> dict[str, list[str]]:
    found: dict[str, list[str]] = {}
    for file in sorted(CONFIG.glob("apps/taskflow-*.yaml")):
        digest = re.search(r"sha256:([0-9a-f]{64})", file.read_text(encoding="utf-8"))
        if digest:
            found.setdefault(digest[1], []).append(file.stem.removeprefix("taskflow-"))
    return found


def main(library: str, repaired: str, files: list[str]) -> int:
    runs_in, affected = environments(), 0
    for file in map(Path, files):
        components = json.loads(file.read_text(encoding="utf-8")).get("components", [])
        versions = {c["version"] for c in components if c["name"] == library}
        where = ", ".join(runs_in.get(file.stem, [])) or "nowhere"
        for version in sorted(versions, key=parts) or [None]:
            bad = version is not None and parts(version) < parts(repaired)
            affected += bad
            verdict = "AFFECTED" if bad else "not affected"
            print(
                f"{file.stem[:12]}  {library} {version or 'not in it'}  {verdict}  runs in: {where}"
            )
    return 1 if affected else 0


if __name__ == "__main__":
    if len(sys.argv) < 4:
        sys.exit(__doc__)
    sys.exit(main(sys.argv[1], sys.argv[2], sys.argv[3:]))
