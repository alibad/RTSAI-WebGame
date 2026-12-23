# Release 23 Dec 2026: six new factions, full data build from main

Owner asked for all the work to be finished (23 Dec 07:00 UTC), then lifted the push and vercel block on the PC and said
"try again" (16:05 UTC), after a report that named the failing comparison check below.

## What shipped

- Six more playable factions: United States, Poland, Orchid Shield, Obsidian Directorate, Russian Federation and Ukraine
  (22 nations, was 16), with everything else on RTSAI-Mod main up to 0c9672e, including the orbital layer.
- Page main `4e57828`, runtime `rt-b110f44da294/` (new: source 4e57828, engine 8dfa3b12ea, mod snapshot 1d2739d0),
  data `data-fe2c43cda331/` (new, full build, bundle `56cf8955654e1eefdb8c`). Vercel
  `dpl_89R3rwZkAEne4qjDutm7u8ooWo3y`, standard build machine; Build Minutes still $0.
  Receipt `D:\Builds\RTSAI\play-release\releases\2026-12-23T16-06-18-514Z\receipt.json`.
- Nation picker: flags for the six (they showed "?") and their place among the modern nations.
- Classic is carried over unchanged from the live bundle.
- Retired `data-412d5591f280/` and `data-fc10283c4329/` for the 20,000-file limit: their saves load from b278dc92 and
  83f21e31 (both proven, 2,643 entries each). Cloudflare now 18,024 files.
- Roll back to `dpl_J9QQjaBFc1FTjdA4izjZvdxJcz29` (21 Dec voices release).

## Checks

- Gameplay check: 5,628 deaths / 2,204 impacts, 0 failures; effects test pass; weapon fidelity 0 new.
  "Both games agree" FAILS: 23 new for RA2 (20 are accepted differences that now also cover the new factions; 3 have a new
  desktop value only: Tanya's and the Sniper's damage to armour, the Spy's sight) and 4 for Classic (old names, as already
  live). The faction catalog check FAILS: three copies are behind the master. Both are warn-only in the release tool.
- Source, typecheck and 31 unit scripts pass (`2026-12-23T10-31-16-481Z`); the 8 browser tests pass on a local page of
  the same page source (static-modes needed its nation count raised from 16 to 22).
- The gate's own release step was not run separately; `prepare` made the same build and passed its smoke test, 5/5 on the
  Cloudflare roots. The uploaded RA2 bundle is byte-identical to the one the gameplay check read.
- Live: BUILD.json, flags and the sign-in page checked, no page errors. Not played signed in.

## Not in this release

- New voices and announcers for five of the factions (RTSAI-Mod 3a9d93f, landed during this build).
- Titles, taglines and unit stories for the six: RTSAI-Web's catalog copy is still revision 2026-12-06.3.

## How it was built

Recipe of docs/RELEASE-20261121-FULL.md, with the original RA2 art from `OpenRA/Support/Content/ra2`. Scripts, logs,
proofs and check reports: `D:\Generated\RTSAI\release-main-20261223`.
