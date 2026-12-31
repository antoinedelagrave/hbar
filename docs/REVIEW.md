# Reviewing a change

How a change to Hbar is checked before it lands. Three rules hold it together:

1. Every change reaches `main` through a pull request: one feature per branch, pushed the day
   it is written, merged once CI is green, its fresh review is done and, for a change under
   `HbarApp/`, the maintainer has done its on-screen pass ("On screen"). The ruleset
   (`.github/main-ruleset.json`) has no bypass, so a PR and green CI are required for releases
   too; the review and the rest are kept by hand.
2. `scripts/check.sh` passes first. It builds and tests with warnings as errors (the tests run
   TeX), builds the app with the Command Line Tools as the Homebrew cask does, and checks the
   signature and version. CI runs the build, the tests and the app build on GitHub; the checks
   written in `check.sh` itself (scan entries, the icon hash, the CPU-limit report, quarantine,
   the version match) run only locally.
3. Every accepted review finding leaves something behind: a regression test that fails on the
   old code, or a line under "Recurring classes". A class found a second time gets a check (a
   test or a line in `check.sh`), not a second line.

## Depth by path

Every change gets one fresh review, whatever it touches (see Rounds). The table sets what that
review adds.

| Change touches | Why it is risky | The fresh review adds |
| --- | --- | --- |
| `HbarCore/Render.swift` (log, stamp), `Repair.swift`, `Explain.swift`, `Syntax.swift`, `LaTeXiT.swift`, any HbarCore file reading TeX's log | Scans text a preamble, a pasted source or a reopened PDF controls | A hostile-input timing probe |
| TeX's process in `Render.swift` (sandbox, limits, environment, flags) | The trust boundary | A probe with the real binaries |
| `HbarApp/` | Look and behaviour | The "UI" line under Recurring classes; then the maintainer's on-screen pass |
| README, assets, docs | Stale or contradicting text | A read against what shipped |
| A release | Everything at once | A change of its own: its one review reads the diff since the last tag, at each touched row's depth; then the release list |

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
  fails; a first ratio of x10 or more is timed again on the fastest of three runs, as one run
  took a busy machine's pause for a quadratic cost). Most linear calls stay under 20 ms, so a
  fast super-linear scan is held only by the absolute bounds. An entry whose scans sit behind
  a structural check wraps its input so it passes (the align frame, a minimal PDF): a bare
  run never reaches them. A new scan of
  untrusted text adds its entry point there, a new shape a line in its lists; a fix is checked
  by that test, not only by a probe of the one input that found it. Each new branch of a scanner
  (a `\verb` skip, a comment skip) gets a piece that reaches it: a test whose inputs never enter
  the branch passes whatever the branch costs, and so does one whose match test never succeeds
  at every place (a blank tail over a run of blanks). An entry with two untrusted
  inputs (a source and a name TeX quotes from it) also gets an entry growing both at once: each
  long alone hid a quadratic search of one in the other. Scans with inputs of their
  own keep their tests (`stampScansAreLinear` through TeX, `readerScansAreLinear` on PDF bytes).
  `check.sh` fails when a public HbarCore func or init taking text or bytes (String, Substring,
  StringProtocol, Data, NSString, or arrays of these or of Character or UInt8) has no call with its first
  label in that test's entries (comments and labels dropped) and no stated reason in `check.sh`,
  and refuses a `public extension` (its members carry no `public` to read). A missed entry was
  found by review only. It does not see internal scanners (`errorSummary`, `stopRange`, the
  misses of past rounds), scans behind an `Equation` (`render` reads TeX's log), a second
  overload with the same first label, URL or Sequence readers, public members of an extension
  of String, Substring or Data (the text is `self`), public subscripts, bare Character or UInt8
  parameters, an entry label holding an escaped quote, and parameter types the grep does not
  spell (`borrowing`/`sending` text, nested arrays `[[String]]`, `Set<String>`, `[UInt16]`,
  `ArraySlice<UInt8>`, tuples, NSMutableString, NSAttributedString, AttributedString): those
  stay the review's, and `check.sh`'s comment lists the rest.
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
- An API that depends on the SDK guarded by `#if compiler(...)`: the Command Line Tools carry
  several SDKs side by side and Swift 6.4 builds against a 26 SDK too. Guard on the module's
  version, `#if canImport(FoundationModels, _version: 2)` (2 from the macOS 27 SDK on).
  Manual: `DEVELOPER_DIR=/Library/Developer/CommandLineTools
  SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk swift build` (with Xcode
  selected, SDKROOT alone still builds against the 27 SDK and passes on the bug).
- A Model `didSet` with side effects runs on equal writes too: `ValueStepper` commits on
  every focus loss, so an unguarded `didSet` acted on a click into the field (the font size
  dropped a reopened equation's size). Guard with `guard x != oldValue else { return }`.
  Manual: the app target has no tests; probe the Model headless.
- A test that awaits while a blocking call (TeX's `waitUntilExit`) holds a cooperative-pool
  thread: parallel tests fill the pool (one thread per core) with blocking renders, and the
  await resumes only when one ends (0.6.1's main CI: a poll saw TeX only after its 30 s
  timeout). Block on a `Thread`/semaphore instead. Manual: the test alone with
  `LIBDISPATCH_COOPERATIVE_POOL_STRICT=1 swift test --filter NAME` (a one-thread pool).
- Bytes compared where only content is stable: a binary plist of a Swift dictionary (the
  LaTeXiT tag) orders its keys by a seed each dictionary instance draws, so two calls of
  `tag(for:)` in one process can differ (6 or 7 distinct byte strings in 2,000 calls). It
  passed locally and on the PR, then failed on main (0.6.1). Compare decoded plists. Manual:
  grep the tests for `tag(for:` next to `==`.
- A Homebrew download's quarantine reaching the built app: the cask quarantines the sources
  before `make-app.sh` runs, and `cp` (even `-X`) puts it back on a copied source (the icon,
  0.4.0 and 0.6.0). Guard: `check.sh` quarantines the copy's sources and fails on any
  quarantined file in the app.
- A repair rule that returns a wrong answer which compiles, where the model or nothing was
  right (a misspelling rule turning `\sgn` into `\sin`, escaping the `&` of a tabular in prose).
  An eval made of real typos does not see it: it measures what a rule finds, not what it breaks.
  A rule's output that `propose` treats as certain (unwraps, substitutes) is also where the
  model starts, so a wrong certain output spoils the model's answer too (`\bra{a}\ket{b}` is
  kept out of it). Guard: `repairNearMisses` (NearMissTests.swift: what the rules alone give for
  each near miss and each input a review found, no model, so CI runs it), plus
  `textSpecialsSpareWhatIsNotText`, `urlArgumentsCompileInTexttt`, `substitutesHandOn`, and
  `undefinedCommandsAskTheModel`, which runs only where Apple Intelligence does (not in CI). A
  new rule or a new order in `propose` adds its near misses there first (commands of packages
  not loaded, names of one to three letters, alignments and keys in prose, URLs). A guard on the
  model's answers counts its cost too: a right answer it refuses is a repair lost.
- The error mark on the wrong token: TeX's `l.` line stops after the whole argument of a macro
  (`\frac{\alpah}{b}` stops at `}`), and an unclosed group is noticed where TeX gives up. Guard:
  `errorsPointIntoTheSource` (RoundTripTests.swift), with cases inside macro arguments.
- Text built on the marked token (a sentence, a label) assuming the mark is the mistake: TeX
  often marks a neighbour (the `}` closing `\text{x^2}` or a macro's arguments, a macro whose
  definition fails). Hand-made (message, token) pairs never show it, and a guess from the
  preamble's text misreads comments and every defining command it does not list: say what TeX
  printed (`TeXError.undefined`, from its context line), or show TeX's line. The repair rules
  edit the last command of TeX's `l.` line (`Repair.undefinedCommand(in:)`), which is not always
  the one TeX names: a macro whose definition uses it (`\sgn ->`), also inside an argument
  there (`\ensuremath{\operatornme{..}}`, where TeX's top line reads `<argument>`, not the
  macro), or a neighbour (`\frac\alpah\beta`). No rule edits a command other than the one TeX
  names. Guard: `explainsWhatTeXMarked` (ExplainTests.swift), pairs produced by real renders,
  each with a near miss that reads the other way (a commented-out definition, a blank line in
  math); `rulesLeaveADefinitionAlone` (RepairTests.swift, with bodies where the command comes
  first and inside an argument, and a macro storing the source's command, whose fix stays;
  `repairNearMisses` runs the default preamble only); a new consumer of the mark adds its own.
- Readers of TeX's message that know one form: the summary starts with `! ` or, under
  `-file-line-error` (the arguments field's example), `./eq.tex:7: `. Guard:
  `explainsFileLineErrors`, `errorsPointIntoTheSource`, `explainsWhatTeXMarked` (a render with
  the flag); a new reader adds a case for both.
- One context line read as one log line (`stopRange`, `undefinedCommand(inLog:)`): TeX wraps
  its log at max_print_line (79), and context lines reach error_line (79), so they never wrap
  by default; an arguments field raising error_line above max_print_line (`-cnf-line=`) cuts
  them, and the mark and the sentence name a cut command (`\mathr`). Known limit, manual.
- Span arithmetic on one prefix/suffix diff (`changedRange`: a repair's mark, its label):
  insertions next to the span, repeated characters around it, control
  symbols (`\&`), an escaped backslash before letters (`a\\bb` to `a\\b` reads a command
  `\b`: known, only a model's answer makes it), surrogate pairs split by the diff (known:
  a model's answer changing one emoji leaves half of it in the mark and the label), and the empty
  span of a repair that only deleted, reaching a consumer that needs a length (the flash showed
  nothing). Guard: `repairMarksOnlyWhatItWrote` (with `markedRange`'s deletions),
  `fixLabelNamesTheCommandItLeaves`; a new function on the diff adds those near misses.
- A fix applied to one element and missed on its siblings with the same property (an edge on
  cards, not on the button with the same fill). Manual: grep every user of the property.
- A value source swapped for one that is equal only under the current settings (the screen's
  frame for the menu bar's; the editor's current text for the failed render's, which differ
  while an edit waits for its render). Manual: name the setting under which they differ.
- UI: cite the HIG page (`docs/hig/`, a local copy of Apple's Human Interface Guidelines, not
  in git); judge crispness at 1x; Esc cancels the current action before it closes; hand-drawn
  controls carry an accessibility representation; an async action runs once at a time, and
  Esc or closing the view that started it cancels it (a result landing behind a closed box);
  a window kept open because another is open checks that the other is in use, not only
  visible (the panel floated over other apps while the settings sat behind them);
  a view kept inside its container is checked on all four edges at the smallest sizes the
  grips allow; a layout is checked under every text it can hold, the shortest companion first
  (equal-share chips were cut under a short line). Manual: headless probes click Buttons
  (`NSApp.postEvent` mouseDown and mouseUp at window coordinates) but do not drive
  `onTapGesture` or the accessibility tree.
- Callbacks AppKit sends by selector to an object that is not an NSResponder (a tracking
  area's owner): Swift exports `mouseEntered(with:)` as `mouseEnteredWith:` there, so
  `mouseEntered:` never arrives and nothing fails; name the selector (`@objc(mouseEntered:)`).
  The squiggle's hover never opened the box, unseen because probes called `Model.hover`
  directly. Manual: the real pointer (a driven take or a person), not the model's entry point.
- A view hidden from accessibility inside an AppKit container (`setAccessibilityElement(false)`
  on an NSScrollView's ruler) can take its siblings with it: the scroll view then listed no
  children, and VoiceOver lost both editors, unseen because the hiding was the fix for a
  review finding (now: the ruler stays an element, and the scroll view lists only the text).
  Manual: dump the AX tree of the changed views from a second process (the
  demo driver's DRY run prints it) and diff it against the last release's.
- Text-view changes that skip the delegate: under TextKit 2, undo, redo and marked text change
  the storage without `textDidChange`, so a binding fed only from it went stale (since the
  first commit); and an edit finished a turn later loses to a SwiftUI update in between that
  writes the model's older text back. Manual: an off-screen probe of undo, redo, an update in
  the same turn, and `setMarkedText`, reading the view and the model after each.
- Two models of the same text that must agree: a count of lines kept beside TextKit's (U+0085
  is a paragraph break to NSString, not to TextKit 2: every line number below one read one
  too high, only once scrolled past it). Manual: compare against TextKit's own fragments, at
  the top and scrolled to the end, with every separator.
- Main-thread work proportional to the whole text on every keystroke (the gutter laid out from
  the document's start: 159 ms at 8,000 lines). Manual: time a keystroke at 2,000 and 8,000
  lines; the cost grows with what is visible, not with the length.
- A SwiftUI removal transition drawn under its sibling: ZStack order holds during the
  transition, so a fade-out behind an opaque card looks instant (`.zIndex`). Manual: capture
  frames every 40 ms across the removal.
- Docs: README to-dos the change completes, struck lines that contradict what shipped, open
  bug lines, GIF alt text against its frames, a demo GIF older than the UI it shows, private
  wording in public files, and after a removal or rename a grep of the old names over Sources
  (comments kept naming deleted types). Manual.
- Commits: one logical change each, a short subject, `Fixes: <12-char sha> ("subject")` when
  the bug came from a known commit.

## On screen

What headless checks cannot see, so a person judges it.

Before building a visual change (a look, a layout, an animation): an options sheet. Every
option rendered in the same state, side by side and labelled: pictures for a look, looping GIFs
for motion (each loop ending at rest, at 1x beside an enlargement), with a measured number
where size or timing is the question, and the HIG's reading of each. The maintainer picks; only
the pick is built.

The on-screen pass: before a change merges, the lines below that the change can affect; at a
release, all of them, and every line under "Not seen on screen" in the project's private notes
(not in git) is checked or moved to their known limits: none survives a tag.

- The real pointer: hover, clicks, a drag out to another app (Keynote).
- Real keys: the hotkey, Esc, ⌘W, `⌘,` (Settings), and typing in the editors.
- Focus: switching apps with the panel or the settings open, pinned and not.
- A 1x screen: hairlines, symbols and the squiggle crisp.
- Light and dark appearance, Increase Contrast.
- VoiceOver (⌘F5) on new controls; Reduce Motion on new animations.

## Release

- The on-screen pass done in full (above) before the tag.
- `Sources/HbarCore/Version.swift` bumped (the tap's `bump.sh` checks it against the tag).
- Tags: `git tag` against `git ls-remote --tags origin`; a stray local tag goes public on the
  next `git push --tags`.
- A GitHub Release, not only a tag: the in-app update check reads `releases/latest`.
- Tag the release PR's commit on `main`, after it merges (`git switch main && git pull`
  first; a squash or rebase merge leaves the branch's commit off `main`), and only once its CI
  run is green: `gh run list --commit $(git rev-parse HEAD)` (the
  full sha; a short one matches nothing); wait for a run still going. The "app (Xcode 26)" job
  (Xcode 26.6) is the only check of an older toolchain than ours, and the cask ships from the
  tag. Nothing builds Xcode 26.0-26.3, the newest a macOS 15 user can have: README says so.
- The demo GIF retaken if the UI changed.
- `scripts/icon.sh --check` (in `check.sh`, local only: CI has no Icon Composer step) compares
  the `.icon` source with the hash recorded at the last compile; it does not read `Assets.car`
  or `AppIcon.icns`, so after an icon edit run `scripts/icon.sh` and look at the built app's
  icon.
- After the tap's bump: a real `brew upgrade --cask hbar`; the app launches and
  `xattr -r /Applications/Hbar.app | grep quarantine` prints nothing.

## Rounds

A change's verdict is decided before its code, so reviews end instead of repeating:

1. Acceptance first: the change lists what it must fix and what it must leave unchanged (near
   misses: inputs it should not touch). Both are tests before the code exists; a new repair rule
   passes its near misses (`repairNearMisses`) before its gains are measured, and each accepted
   finding about a rule adds a line there.
2. One fresh review per change. Each finding is sorted by what it does to the person: a wrong
   answer, or one worse than before, is fixed with a test that fails first; "no repair" or a rare
   degraded answer is a known limit, one line in the project doc, fixed only when the fix
   deletes code or is one line, or comes with the fix of a wrong answer.
3. Fixes from a review get a second review only when they add code to a path whose row above
   adds a probe (untrusted scans, TeX's process), and that review covers the fixes' diff alone.
   Findings in the fixes themselves mean the design is producing them: ask whether the code
   should exist before patching again.

## Brief for a fresh reviewer (person or agent)

You get the diff (untracked files included), this file and the intent of the change, not the
conversation that wrote it. Start with the large issues. Settle each suspicion with a probe
before reporting it. Report each finding with its severity, its evidence (a command and its
output, or file:line) and whether it is verified or inferred; then list what you checked and
found sound.
