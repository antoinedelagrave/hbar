# Hbar

Write LaTeX in the menu bar with a custom preamble, efficient font handling and built-in Apple Intelligence fixes via [Foundation Models](https://developer.apple.com/documentation/foundationmodels). Get a vectorized equation to drag and drop into Keynote, PowerPoint, Word, etc.

<img alt="Hbar is opened from the menu bar and pinned; a Libertinus line is added to its preamble, which folds back; an integral is typed with a slip, \farc, which the error box names and fixes; it is dragged onto a Keynote slide; an older equation is cut from the slide, reopened from the clipboard with its own preamble, switched to Libertinus with Use mine and dragged back next to the integral" src="assets/demo.gif">

## Installation

### Requirements

- macOS 15.6 or later.
- A TeX distribution ([MacTeX](https://tug.org/mactex/)).
- Xcode 26 or later, or the Command Line Tools for Xcode 26 or later (`xcode-select --install`; an older version updates in Software Update): Hbar is compiled on your Mac. The oldest version tested is 26.6, which needs macOS 26.2; on macOS 15 (Xcode 26.3 at most) the build is untested.
- Optional: Apple Intelligence, turned on in System Settings > Apple Intelligence & Siri (a Mac with M1 or later, macOS 26 or later), to repair LaTeX with Apple's model running on your Mac.

> A TeX distribution can easily be installed through Homebrew using the command: `brew install --cask mactex-no-gui`.

### Homebrew

Install the cask with Homebrew:
```bash
brew install --cask antoinedelagrave/tap/hbar
```

and open the app using Spotlight.

### From Source

Or, build it from source, in a clone of this repository:
```bash
./make-app.sh  # builds .build/Hbar.app and the hbar command in .build/release/
open .build/Hbar.app
```

## Usage

### Menu bar app
- Open it with: ⌃⌥⌘L (change it in the settings), the menu bar icon, the Dock or Spotlight. Close it with ⌘W or Esc (Esc first stops a repair, then closes the error box).
- Right-click or Control-click the menu bar icon for About Hbar, Settings, Check for Updates and Quit Hbar.
- Type LaTeX expressions and watch the preview follow in display, inline, text or align mode on a transparent, white or coloured background.
- Drag the equation into your slides, or copy and paste it, as a PDF or, for apps that take no PDF, a PNG (the Format menu above the preview).
- Reopen an equation to edit it: Open from Clipboard after copying it in Keynote (a PDF one), or drop a PDF (or a PNG from Hbar) on the window. LaTeXiT's equations are compatible.
- Customize your own preamble, and TeX compilation tool between pdflatex, lualatex or xelatex.
- Select fonts by name in the settings (⌘,), for both text and math, and the equations' size.
- Repair a source TeX rejects, with Apple Intelligence's local models (macOS 26 or later): check the fix, then Accept or Revert. `hbar repair` does the same in a terminal.

**Every equation carries its source.** The LaTeX and the whole preamble travel inside the PDF or PNG (that is what makes it re-editable), so whoever receives it can read them.

**Reopening someone's equation compiles their preamble.** TeX therefore runs sandboxed: no network, and nothing read under `/Users`, `/Volumes` or the temporary folders (`/private/var/folders`) except fonts, `~/Library/texmf` and TeX's cache `~/Library/texlive`. A preamble that `\input`s your own files needs them in `~/Library/texmf/tex/latex/`. A reopened preamble is never saved as yours.

## How it works

`HbarCore` wraps the source in your preamble and the `preview` package, which crops the page to the ink, and runs the engine under `sandbox-exec`. It then appends an incremental update to TeX's PDF: the page scaled to the chosen size, and the source as invisible text in LaTeXiT's format. TeX's own bytes are never rewritten, because a Quartz redraw corrupted embedded fonts. A PNG is drawn from that PDF at 2 pixels per point (8192 at most on its longest side), with the same source in a text chunk. Reading scans a PDF or PNG for that text, within fixed limits, since pasted files are untrusted. The app and the `hbar` command are thin layers over this library.

## Development
```bash
swift build --build-tests -Xswiftc -warnings-as-errors
swift test -Xswiftc -warnings-as-errors  # round trips under every engine, the sandbox, hostile PDFs
```
The tests run the real engines, so they need MacTeX (or BasicTeX plus `sudo tlmgr install preview lualatex-math`, as CI does) and the Libertinus fonts (`brew install --cask font-libertinus`). The app's interface is checked by hand.

With [mise](https://mise.jdx.dev), `mise run <task>`:

| Task | Does |
|---|---|
| `build` | builds everything, tests included, warnings as errors |
| `test` | runs the tests |
| `check` | the local gate (`scripts/check.sh`): CI's checks plus the Command Line Tools app build |
| `app` | builds `.build/Hbar.app` with the Command Line Tools, as a Mac without Xcode does |
| `open` | quits a running build, builds the app, then opens it |
| `icon` | compiles the app icon (`scripts/icon.sh`, needs Xcode) |

The app icon is an Icon Composer document, `Sources/HbarApp/AppIcon/AppIcon.icon`. After editing it, run `scripts/icon.sh` (needs Xcode) to compile what the build copies.

## To do

### Frontend (following Apple's HIG)

### Backend (functionality-based ideas)

- Review and update CI. (Need for Libertinus? Making sure CI stays efficient.)
- Performance study (CPU usage, processes leaks, etc.).
- Clear button + history.
- SVG export (TeX Live's `dvisvgm --pdf` needs mutool, or Ghostscript older than 10.01).
- Allow for external AI subscription pairing.
- Review project's identity for more generality. E.g. change the logo to be more
  mathematical to make it relatable to mathematicians.

### Bugs (see ./docs/reports/)

## Acknowledgements

- [LaTeXiT](https://www.chachatelier.fr/latexit/) by Pierre Chatelier: the equation format Hbar reads and writes, so equations move between the two.
