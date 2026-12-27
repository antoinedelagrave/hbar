# Reviewing a change

How a change to Hbar is checked before it lands. Two rules hold it together:

1. `scripts/check.sh` passes first. It builds and tests with warnings as errors (the tests run
   TeX), builds the app with the Command Line Tools as the Homebrew cask does, and checks the
   signature and version. CI runs the same steps on GitHub.
2. Every accepted review finding leaves something behind: a regression test that fails on the
   old code, or a line under "Recurring classes". A class found a second time gets a check (a
   test or a line in `check.sh`), not a second line.

## Depth by path

| Change touches | Why it is risky | Review |
| --- | --- | --- |
| `HbarCore/Render.swift` (log, stamp), `Repair.swift`, `Syntax.swift`, `LaTeXiT.swift` | Scans text a preamble, a pasted source or a reopened PDF controls | Fresh review + hostile-input timing probe |
| TeX's process in `Render.swift` (sandbox, limits, environment, flags) | The trust boundary | Fresh review + probe with the real binaries |
| `HbarApp/` | Look and behaviour | `check.sh` + the UI line below; a short manual check beats a headless probe |
| README, assets, docs | Stale or contradicting text | Read against what shipped |
| A release | Everything at once | Whole tree + the release list |

## Recurring classes

Each line: the class, where it hides, what guards it now.

- Super-linear scans on untrusted text. Inputs: TeX's log and PDF (a preamble writes both,
  e.g. `\pdfobj`, `\pdfpageattr`), reopened PDFs and LaTeXiT files, pasted sources, and the
  editor highlighting (main thread, every keystroke), and the model's reply. Shapes: `[^\]]*`
  after an unclosed bracket, `\s*` on both sides of an optional group or of a lazy group
  (`\s*([\s\S]*?)\s*`: cubic), `X*lit X*` with the literal inside X (`[A-Za-z]*cite[A-Za-z]*`;
  an atomic group `(?>...)` fixes it), a match attempted at every position of a long digit or
  blank run, and `Character` APIs (`last`, `removeLast`, `count`, `index(before:)`) called per
  match, which walk a whole grapheme cluster. Unicode counts: a run of combining marks
  (U+0301) is one Character, and it can sit in a `%` comment TeX skips. A scan after TeX exits
  is not bounded by TeX's timeout. Guard: `untrustedScansAreLinear` (ScanTests.swift), every
  pure entry point that reads untrusted text against every hostile shape: over 2 s at 2,000
  characters or 5 s at 8,000 fails, and a call over 20 ms at 8,000 is timed at 32,000 (x10
  fails). Most linear calls stay under 20 ms, so a fast super-linear scan is held only by the
  absolute bounds. An entry whose scans sit behind a structural check wraps its input so it
  passes (the align frame, a minimal PDF): a bare run never reaches them. A new scan of
  untrusted text adds its entry point there, a new shape a line in its lists; a fix is checked
  by that test, not only by a probe of the one input that found it. An entry with two untrusted
  inputs (a source and a name TeX quotes from it) also gets an entry growing both at once: each
  long alone hid a quadratic search of one in the other. Scans with inputs of their
  own keep their tests (`stampScansAreLinear` through TeX, `readerScansAreLinear` on PDF bytes).
- TeX outliving or escaping its limits: process group killed on stop, CPU limit, environment
  passed to TeX (`BASH_FUNC_*`, SHELLOPTS and BASHOPTS dropped: they change `/bin/sh`), shell
  escape. Guard: `timeoutStopsTeX`, `stoppedRenderEndsAtOnce`, `texLimitsItself` (also with an
  inherited `BASH_FUNC_ulimit%%`), `texRunsUnderALowerLimit` (also with SHELLOPTS=errexit),
  `nonFiniteTimeoutRenders`; `check.sh` checks that a kill by a lower inherited CPU limit is
  reported with that limit (a test process cannot lower its own hard limit and get it back).
  Manual: the same message from luaotfload-tool needs a cold font cache; an option added after
  ours (TeX takes the last of two flags) needs a probe with the real binary.
- Code that builds with Xcode only (SwiftUI macros such as `@State` need Xcode's plugin) breaks
  `brew install` on Command Line Tools Macs. Guard: `check.sh`, CI job "app (Xcode 26)".
- A repair rule that returns a wrong answer which compiles, where the model or nothing was
  right (a misspelling rule turning `\sgn` into `\sin`, escaping the `&` of a tabular in prose).
  An eval made of real typos does not see it: it measures what a rule finds, not what it breaks.
  Guard: `misspellingsLeaveNamesThatAreNotTypos`, `textSpecialsSpareWhatIsNotText`,
  `undefinedCommandsAskTheModelFirst`. Manual: for a new rule or a new order in `propose`,
  compare `hbar repair` before and after on near misses (commands of packages not loaded, names
  of one to three letters, alignments and keys in prose, URLs).
- A fix applied to one element and missed on its siblings with the same property (an edge on
  cards, not on the button with the same fill). Manual: grep every user of the property.
- A value source swapped for one that is equal only under the current settings (the screen's
  frame for the menu bar's). Manual: name the setting under which they differ.
- UI: cite the HIG page (`docs/hig/`, a local copy of Apple's Human Interface Guidelines, not
  in git); judge crispness at 1x; Esc cancels the current action before it closes; hand-drawn
  controls carry an accessibility representation; an async action runs once at a time. Manual:
  headless probes do not drive `onTapGesture` or the accessibility tree.
- Docs: README to-dos the change completes, struck lines that contradict what shipped, open
  bug lines, GIF alt text against its frames, a demo GIF older than the UI it shows, private
  wording in public files. Manual.
- Commits: one logical change each, a short subject, `Fixes: <12-char sha> ("subject")` when
  the bug came from a known commit.

## Release

- `Sources/HbarCore/Version.swift` bumped (the tap's `bump.sh` checks it against the tag).
- Tags: `git tag` against `git ls-remote --tags origin`; a stray local tag goes public on the
  next `git push --tags`.
- A GitHub Release, not only a tag: the in-app update check reads `releases/latest`.
- Tag only a commit whose CI run is green: `gh run list --commit $(git rev-parse HEAD)` (the
  full sha; a short one matches nothing); wait for a run still going. The "app (Xcode 26)" job
  is the only check of the older toolchain users build with, and the cask ships from the tag.
- The demo GIF retaken if the UI changed.

## Brief for a fresh reviewer (person or agent)

You get the diff (untracked files included), this file and the intent of the change, not the
conversation that wrote it. Start with the large issues. Settle each suspicion with a probe
before reporting it. Report each finding with its severity, its evidence (a command and its
output, or file:line) and whether it is verified or inferred; then list what you checked and
found sound.
