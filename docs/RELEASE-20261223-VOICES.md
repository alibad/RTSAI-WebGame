# Release 23 Dec 2026 (second): voices, announcers and taglines for the new factions

Owner said "get it all done, go" (18:18 UTC) to the question whether to make this preview live.

## What shipped

- Own unit voices and announcers for the United States, Poland, Orchid Shield, Russian Federation and Ukraine
  (RTSAI-Mod 3a9d93f), and shared Coalition units of the USA, Poland and Orchid Shield no longer answer in mainland
  Chinese (8c19af6).
- Titles, taglines, strengths and unit stories for all six new factions. The release tool now takes the faction text from
  `catalog/factions.json` on RTSAI-Mod's `origin/main` instead of RTSAI-Web's snapshot, which leaves out factions without
  site art. Purely additive: 6 factions and 24 units; the text of the other 7 factions did not change.
- The player's own December voices download before the battlefield sounds (`web/src/sim/match-sounds.ts`).
- Page main `341d2c2`, runtime `rt-c30efcab6832/`, data `data-477510670e7b/`. Vercel
  `dpl_6N7TkoQFox3JMfk4CoKJVMcYc4z8` (promoted from preview `dpl_8Q6GT1yXPJJ2KGjuc2dEyjS5Xswv`), standard build machine;
  build cost $0. Receipt `D:\Builds\RTSAI\play-release\releases\2026-12-23T17-02-48-339Z\receipt.json`.
- Retired `data-85bd9dc45948/` and 15 runtimes that no saved battle names, for the 20,000-file limit. The Cloudflare
  folder holds 17,924 files.
- Roll back to `dpl_89R3rwZkAEne4qjDutm7u8ooWo3y` (first release of 23 Dec); its data and runtime are still served.

## Checks

- Source, typecheck and 31 unit scripts pass (`2026-12-23T17-02-16-827Z`). All nine browser tests pass on the release's
  own page without sign-in. That copy has no NOTICE file, so static-modes ran with the release page's NOTICE added.
- Release smoke test 5/5.
- In the browser, for the five factions: every icon present, no page errors or missing files; signature units speak their
  own lines; the clips heard from shared units fit the expected set for their owner. Each announcer's "Construction
  complete" was matched to its own recording by content.
- Announcer lines are silent until the match's sounds have downloaded (about 2,970 files), as before for every faction.
- Gameplay check: deaths, impacts and weapon fidelity pass. "Both games agree" still FAILS with the same 23 (RA2) and
  4 (Classic) differences as the first release of the day, and the faction catalog check FAILS. Both are warn-only.
- Live: BUILD.json, NOTICE, the sign-in page, the taglines in the live scripts and a new announcer file checked, no page
  errors. Not played signed in.

## Not in this release

- The rtsai.net pages still show seven modern factions; the six new ones join when they have site art.

Scripts, logs and pictures: `D:\Generated\RTSAI\release-voices-20261223`.
