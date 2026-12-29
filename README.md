# Hbar

Write LaTeX in the menu bar with a custom preamble and efficient font handling. Get a vectorized equation to drag and drop into Keynote, PowerPoint, Word, etc.

<img alt="Hbar is opened from the menu bar and pinned; a Libertinus line is added to its preamble, which folds back; an integral is typed and dragged onto a Keynote slide; an older equation is cut from the slide, reopened from the clipboard with its own preamble, switched to Libertinus with Use mine and dragged back next to the integral" src="assets/demo.gif">

## Install

### Requirements

- macOS 14 or later.
- A TeX distribution ([MacTeX](https://tug.org/mactex/)).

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
- Open it with: ⌃⌥⌘L (change it in the settings), the menu bar icon, the Dock or Spotlight.
- Type LaTeX expressions and watch the preview follow in display, inline, text or align mode on a transparent, white or coloured background.
- Drag the equation into your slides, or copy and paste it.
- Reopen an equation to edit it: Open from Clipboard after copying it in Keynote, or drop a PDF on the window. LaTeXiT's equations are compatible.
- Customize your own preamble, and TeX compilation tool between pdflatex, lualatex or xelatex.
- Select fonts by name in the settings (⌘,), for both text and math.
- Repair a source TeX rejects, with Apple Intelligence's local models (macOS 26 or later): check the fix, then Accept or Revert. `hbar repair` does the same in a terminal.

**Every equation carries its source.** The LaTeX and the whole preamble travel inside the PDF (that is what makes it re-editable), so whoever receives it can read them.

**Reopening someone's equation compiles their preamble.** TeX therefore runs sandboxed: no network, and nothing read under `/Users`, `/Volumes` or the temporary folders (`/private/var/folders`) except fonts, `~/Library/texmf` and TeX's cache `~/Library/texlive`. A preamble that `\input`s your own files needs them in `~/Library/texmf/tex/latex/`. A reopened preamble is never saved as yours.

## How it works

`HbarCore` wraps the source in your preamble and the `preview` package, which crops the page to the ink, and runs the engine under `sandbox-exec`. It then appends an incremental update to TeX's PDF: the page scaled to the chosen size, and the source as invisible text in LaTeXiT's format. TeX's own bytes are never rewritten, because a Quartz redraw corrupted embedded fonts. Reading scans a PDF for that text, within fixed limits, since pasted PDFs are untrusted. The app and the `hbar` command are thin layers over this library.

## Development
```bash
swift test  # round trips under every engine, the sandbox, hostile PDFs
swift build -Xswiftc -warnings-as-errors
```
The tests run the real engines, so they need MacTeX (or BasicTeX plus `sudo tlmgr install preview lualatex-math`, as CI does) and the Libertinus fonts (`brew install --cask font-libertinus`). The app's interface is checked by hand.

The app icon is an Icon Composer document, `Sources/HbarApp/AppIcon/AppIcon.icon`. After editing it, run `scripts/icon.sh` (needs Xcode) to compile what the build copies.

## To do

### Frontend (following Apple's HIG)

- ~~Redo the Dock icon with Icon Composer following Apple's conventions.~~
- ~~In the AI settings pane, in the privacy line, add the link to the foundation models official documentation of apple.~~
- ~~Borders must be thinner.~~
- ~~Add colorscheme choices for the editor.~~
- ~~Window "Repaired by Apple Intelligence" should not exist.~~
- ~~When pasting the full environment, the window is too long *with* the preview of the fix in the repair box.~~
- ~~Proper settings icon panes hovering (liquid glass).~~
- ~~Mouse hovering animations on all buttons and functionalities.~~
- ~~Make sure the settings gear icon is the correct one.~~
- ~~Change settings' section formatting (done button being with the reset one at the bottom, the question mark icons are incredibly repetitive which is a sign of bad design).~~
- ~~Use SF Symbols (the app) for the symbols and icons in the menu bar app.~~
- ~~Priority on icons (add text only if truly necessary).~~
- ~~Toggle animations for buttons.~~
- ~~When opening the app: make both the input/output boxes unfold in an smooth, creamy and silky animated way (see the Wifi menubar item as a reference when we toggle "other networks").~~
- ~~"Open from clipboard" button must be at the top.~~
- ~~Verify what is the purpose of the "36pt" wheel... Not so sure we need it.~~
- ~~In settings, use icons for settings items, e.g. (diagonal arrow for launch at login, the cmd symbol for the shortcut, updates, ...)~~

### Backend (functionality-based ideas)

- Clear button + history.
- Allow for external AI subscription pairing.
- Export to png/image format (see whether metadata can be carried with png).
- Review project's identity for more generality. E.g. change the logo to be more
  mathematical to make it relatable to mathematicians.
- Performance study (CPU usage, processes leaks, etc.). Explore parallelism to
  parse the font library.
- Check the push/PR workflow (`.github/workflows/ci.yml`) still fits: no stale tasks or dependencies.
- Ship prebuilt binaries for quick installation.
- Include mise.toml for more systematic dev environment.
- ~~AI should point at the errors and suggest most probable fixes and the user selects.~~
- ~~Embed a local LLM (most likely llama or even better if macOS 27: Apple's native Foundation Models) that fixes syntax errors in a pasted LaTeX expression. This one comes with an "AI" pane in the settings window.~~
- ~~Allow for "pinning" the app when opened, i.e. it always stays on top of other windows (fetch the native macos pin icon).~~
- ~~Add check for updates.~~

### Bugs (see ./docs/reports/)

- ~~AI repair must be able to remove `begin{align}`/`end{align}` blocks.~~
- ~~Toggle/untoggle multiple times the Dock icon option in settings shuts down the app.~~
- ~~Settings pane initialization triggers an unwanted animation. Just on the first toggle. It resizes with a clanky animation.~~
- ~~After quitting the settings pane, the main window must not be animated again.~~
- ~~Dock icon: add an option to the general settings pane (kept on by default).~~
- ~~Warnings during installation (B.G.).~~
- ~~The default background color must be set to white. And, the default for these options is the transparent one.~~
- ~~When closing the settings, the app must remain opened.~~
- CI error:
```bash
installer: Package name is

installer: Installing at base path /

installer: The install was successful.

🍺 basictex was successfully installed!

==> Caveats

==> basictex

You must restart your terminal window for the installation of MacTeX CLI

tools to take effect.

Alternatively, Bash and Zsh users can run the command:

eval "\$(/usr/libexec/path_helper)"

tlmgr: package repository [https://mirrors.ibiblio.org/pub/mirrors/CTAN/systems/texlive/tlnet](https://mirrors.ibiblio.org/pub/mirrors/CTAN/systems/texlive/tlnet) (verified)

tlmgr: saving backups to /usr/local/texlive/2026basic/tlpkg/backups

[1/1, ??:??/??:??\] update: texlive.infra [461k\] (78218 -> 81710) ... done

running mktexlsr ...

done running mktexlsr.

tlmgr: package log updated: /usr/local/texlive/2026basic/texmf-var/web2c/tlmgr.log

tlmgr: command log updated: /usr/local/texlive/2026basic/texmf-var/web2c/tlmgr-commands.log

/Library/TeX/texbin/tlmgr: TLPDB::from_file could not get texlive.tlpdb from: [https://dtw-mirror.rackgenius.com/ctan/systems/texlive/tlnet/tlpkg/texlive.tlpdb](https://dtw-mirror.rackgenius.com/ctan/systems/texlive/tlnet/tlpkg/texlive.tlpdb)

Maybe the repository setting should be changed.

More info: [https://tug.org/texlive/acquire.html](https://tug.org/texlive/acquire.html)

Error: Process completed with exit code 1.

## Acknowledgements

- [LaTeXiT](https://www.chachatelier.fr/latexit/) by Pierre Chatelier: the equation format Hbar reads and writes, so equations move between the two.
```