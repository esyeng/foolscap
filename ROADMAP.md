# Foolscap — road to a public open source release

Target: a repository someone can clone, build, and use as their daily
screenwriting app, with an install path that does not cost you anything and does
not fight macOS. No App Store.

Everything below was checked against the code rather than assumed. Where a
defect is listed it was reproduced; where a worry proved unfounded it is
recorded so nobody spends a day re-investigating it.

## The distribution decision, settled first

It determines everything else. macOS only quarantines files that arrive from a
browser or a downloader — **an app compiled on the user's own machine carries no
quarantine attribute and launches with no warning whatsoever.** Verified against
the current build: no `com.apple.quarantine`, ad-hoc signature, opens clean.

That gives four options:

| Path | User experience | Cost |
| --- | --- | --- |
| **Build from source** | No warning at all. `./build.sh && cp -R build/Foolscap.app /Applications/` | Free. Needs Xcode Command Line Tools |
| **Homebrew tap, build from source** | `brew install --HEAD yourname/tap/foolscap`. No warning | Free |
| **Unsigned zip on GitHub Releases** | "Unidentified developer" — needs right-click ▸ Open, or `xattr -dr com.apple.quarantine` | Free, ugly |
| **Notarised DMG** | Double-click, done | $99/year Apple Developer Program |

**Recommendation: the first two, and skip notarisation until people ask for it.**
Homebrew-from-source is idiomatic for open source Mac tools, costs nothing, has
no Gatekeeper friction, and `brew upgrade` becomes your update mechanism — which
also removes the need for Sparkle. Add notarised DMGs later only if
non-technical writers turn up, and treat the $99 as a distribution convenience
rather than a prerequisite.

## What dropping the App Store removes from the plan

Sandboxing and entitlements, App Review, a store privacy policy, screenshots and
marketing copy, the 15–30% cut, and the hard accessibility gate. Also Sparkle,
if Homebrew handles updates. That is roughly a week of work deleted.

Accessibility stays on the list — not because a store demands it, but because
locking blind writers out of a writing tool is a bad outcome.

## Already verified good

Worth stating, because these are the usual suspects and they are fine:

- **Typing latency.** 1.5 ms per keystroke mid-script on a 120-page feature,
  well under a 16 ms frame. Loading 2,300 elements takes 84 ms. No optimisation
  needed.
- **Undo.** Restores both element type and forced capitalisation after Tab. The
  attribute-mutation paths did not corrupt the undo stack.
- **Fountain round trip.** Elements, text, title page, dual dialogue and scene
  numbers survive write-then-read, including all-caps action and dialogue that
  looks like a parenthetical.
- **No landmine force-unwraps.** The few present are `init?(coder:)` stubs and
  one guarded `fileURL!`.
- **No hardcoded paths** in the build script; it already runs from its own
  directory.

---

## Phase 0 — Make it a repository someone can clone and build

The whole phase is half a day and it is the entire distance to "another person
can use this".

### 0.1 Git repository and licence
Not a git repo yet, and no `LICENSE`. Needs `git init`, a `.gitignore` for
`build/`, and a licence choice — **MIT** if you want maximum reuse, **GPL-3.0**
if you want derivatives to stay open. For a small creative tool MIT is the
conventional and friendlier pick.

### 0.2 Fix the build for other people's machines
`build.sh` hardcodes `-target arm64-apple-macos14.0`. On an Intel Mac that
cross-compiles to arm64 and produces an app that **will not run on the machine
that just built it**. Either drop the explicit target so it builds for the host,
or build both slices and `lipo` them into a universal binary. Universal is
better if you also ship release downloads.
**Effort:** an hour.

### 0.3 Bundle Courier Prime
Foolscap falls back to Courier New, which has different metrics and is not
everywhere. For a tool whose promise is "one page is one minute", pages must be
identical on every machine. Courier Prime is SIL Open Font Licence — bundle it
and include the font's licence file in `Resources`, which OFL requires.
**Effort:** an hour.

### 0.4 A README aimed at strangers
The current one is good but written for you. It needs: what it is in two lines,
a screenshot, requirements (macOS 14+, Xcode Command Line Tools), the build-and
-install commands, and an explicit "this is not notarised, here is why that is
fine when you build it yourself" note so nobody files a Gatekeeper issue.

---

## Phase 1 — Defects that lose people's work

These are bugs, not missing features. Fix before inviting anyone.

### 1.1 Structural markers are lost on save *(confirmed data loss)*
A file containing

```
# Act One
= She finally leaves.
Action [[check this line]] here.
```

parses into plain Action elements with the `#`, `=` and note semantics stripped,
and **writes back without them**. Open an outline-heavy script from another app,
save, and the act breaks and synopses are gone.

**Fix:** first-class Section, Synopsis and Note elements — Sections would also
turn the sidebar into a real act/sequence outline — or at minimum preserve them
verbatim so round trips are lossless.
**Effort:** two days as real elements, half a day preserve-only.
**Highest priority in the project.** Silent data loss is the worst bug class,
and it is the one thing that would make an early adopter abandon the tool.

### 1.2 Paste does not recognise elements *(confirmed defect)*
Pasting

```
MARA
You're late.

He shrugs.
```

yields three Action paragraphs. Anyone moving a scene in from Notes, an email or
another app silently loses their formatting.

**Fix:** run pasted plain text through the Fountain parser and insert typed
elements as one undoable edit. Keep Paste and Match Style as the literal-text
escape hatch.
**Effort:** a day with tests.

### 1.3 No (MORE) / (CONT'D) at page breaks
`paginate()` breaks wherever a line overflows, with no element awareness. A
character cue can strand alone at the foot of a page with its dialogue overleaf,
and split dialogue gets no `(MORE)` below or `CHARACTER (CONT'D)` above.

**Fix:** element-aware pagination — never split a cue from its first line of
dialogue, never end a page on a scene heading, insert `(MORE)`/`(CONT'D)`, never
break inside a dual dialogue pair.
**Effort:** two to three days. The difference between "prints" and "prints
correctly" to anyone who reads scripts professionally.

### 1.4 Emphasis markup shows as literal asterisks
`She *whispers* the **name** he _never_ says.` displays and prints with the
asterisks visible. Common in real Fountain files.

**Fix:** parse `*italic*`, `**bold**`, `_underline_` into character attributes,
render them, regenerate the markers on save.
**Effort:** two to three days; the fiddliest item here, because the markers must
survive editing.

### 1.5 Final Draft (.fdx) import and export
FDX is where most working screenwriters live, and it is plain XML that maps
cleanly onto the element model. In an open source project this is also the
single most attractive thing for a contributor to pick up.
**Effort:** three to four days both directions with a test corpus.

---

## Phase 2 — Infrastructure that makes contribution possible

More valuable in open source than in a solo project: this is what decides
whether anyone else can safely change the code.

### 2.1 XCTest and GitHub Actions
The two homegrown suites (80 checks) are genuinely good, but bespoke and
invisible to a contributor. Port to XCTest so `xcodebuild test` runs them, and
add a workflow that builds and tests on every push and pull request. Keep
`--selftest` in the shipped binary as a smoke test.
**Effort:** a day and a half, including the Xcode project conversion that
`xcodebuild` needs.

### 2.2 Release automation
A tagged commit should produce a universal build, a zip, and a GitHub Release
with notes, via Actions. Manual release steps rot immediately.
**Effort:** half a day.

### 2.3 Homebrew tap
A `homebrew-foolscap` repo with a formula that builds from source. Gives you
`brew install` and `brew upgrade` with no signing, no quarantine, no Sparkle.
**Effort:** half a day.

### 2.4 Contributor documentation
`CONTRIBUTING.md` with build and test instructions, and a short architecture
note. The codebase is 3,300 lines across ten focused files and is genuinely
approachable — but only if someone explains that `ScriptRenderer` is the shared
truth for both the editor and the PDF, and why dual dialogue uses text tables.
**Effort:** half a day. Punches far above its weight for attracting help.

### 2.5 Versioning and changelog
Semantic versioning, a `CHANGELOG.md`, and the version threaded into
`Info.plist` from one place instead of being hand-edited.
**Effort:** two hours.

### 2.6 Issue templates and good first issues
A bug template that asks for the macOS version and a sample `.fountain` file.
Several Phase 4 items are ideal starter tasks — label them.
**Effort:** two hours.

---

## Phase 3 — Behaviour people expect

- **Find *and Replace*.** Only Find is wired; `usesFindBar` already supports
  replace. *Two hours.*
- **A4 paper.** Page geometry is hard-coded to US Letter. Everywhere outside
  North America prints A4 and the page count changes with it. Needs a
  per-document setting stored in the file. *A day.* **Do this early — an
  open source project gets international users immediately.**
- **Preferences window.** Font size, paper size, default author. Everything is
  a constant today. *A day.*
- **Accessibility.** The editor exposes no accessibility label; sidebar, status
  bar and element pop-up are unlabelled. *A day.*
- **Localisation scaffolding.** ~150 user-facing strings, none wrapped in
  `NSLocalizedString`. In open source this pays off unusually well: contributors
  will supply translations for free, but only if the strings are extracted.
  *Half a day now, several days later.*

---

## Phase 4 — Screenwriting features, and good first issues

Ordered by how often they come up in real use. Most are self-contained enough to
hand to a contributor.

- **Character and scene reports.** Line counts per character, scene lengths,
  location lists. Cheap against the element model. *Two days. Good first issue.*
- **Dialogue-only / actor's sides printing.** *One day. Good first issue.*
- **Locked scene numbers.** Numbers are always sequential; production drafts
  need `A5` to stay put. Requires storing numbers per element. *Two days.*
- **Index cards / outline reordering.** Drag scenes to reorder. The most-loved
  feature in Final Draft and Celtx. *Four to five days.*
- **Revision marks and coloured pages.** Essential in production, irrelevant
  before it. *Three to four days.*

---

## Phase 5 — Later

iCloud or folder sync, typewriter and focus modes, a dark page option, session
page goals, full-screen distraction-free mode.

Deliberately **not** planned: telemetry or crash reporting. For a small open
source writing tool, GitHub issues are the right feedback channel and shipping
no analytics is a feature you can advertise.

---

## Suggested order

1. **Phase 0 entire** — half a day. After this, anyone with a Mac can build and
   run it. This is the whole distance to "public".
2. **1.1 structure markers** and **1.2 paste** — two and a half days. The two
   bugs that destroy user work.
3. **2.1 CI + 2.2 releases + 2.3 Homebrew tap** — two and a half days. Get the
   pipeline right while the project is small, and you have an install command.
4. **3.2 A4** and **3.1 Find and Replace** — a day and a bit. First
   international-user complaints, pre-empted.
5. **1.3 (MORE)/(CONT'D)** — makes the printed output professionally correct.
6. **1.5 FDX** — the headline feature, and the best contributor magnet.

Roughly **two weeks to a credible public 1.0**, and only the first half day
before you can put it on GitHub and have it be genuinely usable by others.

## What to resist

Index cards and revision marks are the fun features and both are large. Neither
matters until the app builds on someone else's machine, prints correctly, and
stops dropping act breaks on save. Ship the boring phases first — and in open
source the boring phases are also what convinces anyone to help with the fun
ones.
