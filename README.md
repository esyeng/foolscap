# Foolscap

A screenplay editor for macOS that handles the formatting so you can watch the
scene instead of the margins. Native, about 800 KB, opens instantly, and saves
plain-text [Fountain](https://fountain.io) files that work in Final Draft,
Highland, WriterDuet and Celtx — so nothing you write is trapped in here.

![A page exported from Foolscap, showing dual dialogue and scene numbers](docs/example-page.png)

## Install

Foolscap is not distributed as a signed download, so you build it yourself. This
takes about thirty seconds and, because you compiled it locally, macOS raises no
Gatekeeper warning at all — that only applies to apps downloaded from the web.

You need macOS 14 or later and the Xcode Command Line Tools
(`xcode-select --install` if you have not got them).

```bash
git clone https://github.com/esyeng/foolscap.git
cd foolscap
./build.sh
cp -R build/Foolscap.app /Applications/
```

`build.sh` produces a universal binary that runs on both Apple silicon and
Intel Macs, and runs the test suites before it finishes. Pass `--native` to
build only for your own machine, which is faster while developing.

## Writing

The editor formats as you type. You are always in one of six elements, named in
the pop-up at the bottom left.

| Key | What it does |
| --- | --- |
| `Tab` | Next element type |
| `Shift-Tab` | Previous element type |
| `Return` | Ends the element and starts the one that usually follows |
| `⌘1`–`⌘6` | Jump straight to an element type |
| `⌃D` | Pair this speech with the one above as dual dialogue |
| `⇧⌘N` | Show or hide scene numbers |
| `⌘F` | Find |
| `⇧⌘E` | Export PDF |
| `⌘P` | Print |
| `⌘/` | Open the help window |

Type a slug line first — start with `INT.` or `EXT.` and Foolscap recognises it and
sets it in bold caps. Press Return for action, Tab for a character cue, Return
again for dialogue. That loop covers most of a screenplay.

Things that happen on their own:

- Typing `INT.` or `EXT.` at the start of an action line turns it into a scene
  heading.
- Scene headings, character cues and transitions are forced to capitals.
- Switching to a parenthetical inserts the brackets and puts the caret inside;
  leaving it empty throws it away again.
- Return on an empty character cue drops back to action rather than stranding
  the cue.
- Character names you have already used autocomplete in cue lines.
- Dashed lines show where pages will break, with a running page count in the
  status bar.
- The status bar names the element you are in and what Return will do next.
  Hover anything for a tooltip, or press `⌘/` for the full reference.

`Return` after each element goes: scene heading → action, character → dialogue,
parenthetical → dialogue, dialogue → action, transition → scene heading.

## Dual dialogue

Two characters talking over each other, printed side by side. Write both
speeches one after the other as normal, put the caret in the second, and press
`⌃D`. The pair moves into two columns; `⌃D` again splits them apart.

It is stored as Fountain's `^` marker on the second character cue, so other
screenwriting apps read it as dual dialogue too. The columns use real text
tables, which means the editor and the exported PDF place them identically.

## Scene numbers

`⇧⌘N` numbers every scene in order and prints the number in both margins, the
way a shooting script does. Numbers are stored in the file as `#1#`, `#2#` and
renumber themselves whenever you add or move a scene. Opening a file that
already has scene numbers switches numbering on.

Numbers are always sequential — Foolscap does not preserve locked numbers such as
`A5` from a production draft. It is a writing tool, not a scheduling one.

## Page layout

Standard US spec formatting: 12pt Courier on US Letter, 1.5" left margin, 1" on
the other three sides, 6 lines per inch. Dialogue runs 3.5" wide from 1" in,
character cues sit at 2.2", parentheticals at 1.6", transitions flush right.
Page one is unnumbered; the rest carry a number top right.

Pages come out identical on every machine if you bundle Courier Prime — see
[`Resources/Fonts/README.md`](Resources/Fonts/README.md). Without it Foolscap falls
back to Courier New, which is very slightly different.

## Files

Documents are saved as `.fountain` — plain text, readable in any editor, and
portable to every other screenwriting app. The title page (File ▸ Title Page…)
is stored in Fountain's own key/value block, so it survives a trip through other
software.

- **Export PDF** (`⇧⌘E`) — standard spec layout, title page in front, first page
  unnumbered.
- **Export Plain Text** — an indented copy with no markup, for someone who just
  wants to read it.

## Known limitations

Honest about where it is not finished yet:

- Fountain emphasis (`*italic*`, `**bold**`, `_underline_`) shows as literal
  asterisks rather than styled text.
- Sections (`#`) and synopses (`=`) from other apps are read as action, and are
  not written back — so they are lost if you save such a file.
- Pasted text is not parsed into elements; it arrives as action.
- Page breaks are not element-aware, so a character cue can be orphaned at the
  foot of a page and split dialogue gets no `(MORE)` / `(CONT'D)`.
- No Final Draft `.fdx` import or export yet.
- Page size is US Letter only; no A4.

[`ROADMAP.md`](ROADMAP.md) plans all of these, in the order they matter.

## Development

```bash
./build.sh --native     # faster build, this machine only
build/Foolscap.app/Contents/MacOS/Foolscap --selftest   # parsing, pagination, PDF
build/Foolscap.app/Contents/MacOS/Foolscap --uitest     # editor behaviour
```

Both suites run automatically as part of `build.sh`; together they are 80
checks. `--uitest` takes an optional output path and renders the editor to a PDF
there, which is useful when changing layout. `--selftest` leaves a page
exercising dual dialogue and scene numbers at
`$TMPDIR/foolscap-selftest-features.pdf`.

| File | Contents |
| --- | --- |
| `ElementType.swift` | Element types, page geometry, paragraph styles |
| `ScriptRenderer.swift` | Elements to styled text — shared by editor and PDF |
| `Fountain.swift` | Fountain reader and writer |
| `ScreenplayTextView.swift` | The editor: typing rules, page breaks, completion |
| `ScreenplayDocument.swift` | Document, save/open, export, print |
| `DocumentWindowController.swift` | Window, scene navigator, status bar |
| `PDFExport.swift` | Pagination, PDF rendering, print view |
| `TitlePageSheet.swift` | Title page editor |
| `HelpWindow.swift` | The reference window |
| `AppDelegate.swift` | Menu bar |
| `main.swift`, `UITest.swift` | Entry point and the two test suites |

The one piece of architecture worth knowing before changing anything:
`ScriptRenderer` is the single place that turns script elements into styled
text, and both the on-screen editor and the PDF exporter go through it. That is
why a page looks the same on screen and on paper, and why dual dialogue — which
uses real TextKit table blocks — needed only one implementation.

## Licence

MIT. See [LICENSE](LICENSE).
