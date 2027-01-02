# Session 3: the image

| Image | Size on disk | Download | First build | Build after a change | HIGH or CRITICAL | With a repair | Runs as |
|---|---|---|---|---|---|---|---|
| naive | 1,208 MB | 448 MB | 22 s | 6 s | 441 | 151 | root |
| production | 174 MB | 60 MB | 9 s | 1 s | 54 | 0 | user 10001 |
| small (TC 3.1) | 72 MB | 25 MB | 6 s | 0 s | 6 | 6 | user 10001 |

The list of contents (SBOM) has 109 entries. The naive image also contained the whole Git history, with a practice key in three
commits, because it copied everything.

## TC 3.1: under 100 MB

We changed the base from Debian to Alpine, a very small Linux.

- **Left out:** the package installer, compilers, and most of Debian's tools.
- **The danger:** Alpine has a different C library. A Python package without a ready-made file for it must be compiled, which
  takes minutes and needs the compilers again. All of ours had one.
- **Kept on purpose:** a shell. A "distroless" image has none and would be smaller. But at three in the morning, `kubectl exec`
  is how we look inside.
- **Why production still uses the larger one:** 174 MB is downloaded in seconds, and Debian is what our packages are tested on.
  The 6 findings in the small one have a repair, which a newer base would bring.

## TC 3.2

[cve-triage.md](../cve-triage.md)

## TC 3.3: one name, two kinds of computer

A new Mac has an ARM processor, and most servers have an x86 one. A program built for one doesn't run on the other. `docker buildx`
builds both and publishes them under one name, and each computer downloads its own. Without it, a colleague with a Mac builds an
image that works for them and fails on the server with `exec format error`.

## TC 3.4: twice the same?

Two normal builds of one commit differed in 4 of 8 layers.

1. Every file had the time of its build. With the time of the commit instead, only the packages still differed.
2. Python's prepared files contained the random name of a temporary folder. We now prepare them afterwards, in a fixed place.

Then two machines produced the same image, `c4a6b4ce52e6`.

**Why it matters:** a signature says who built an image, not that the builder was honest. If anybody can build it again and get
the same digest, they can check that nothing was added.
