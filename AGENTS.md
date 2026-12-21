# Scrobr project instructions

- This repository is the Scrobr Flutter **client only**. Treat the Scrob server
  and its API as fixed.
- Never propose, require, or implement server-side changes. Solve every issue
  in this app.
- If something genuinely cannot be done client-side, say so plainly and stop
  there; do not plan around a server change.
- After a release workflow succeeds, rewrite the GitHub release notes from the
  shipped diff using `.skills/release-notes/SKILL.md`; never leave only the
  auto-generated changelog line.

## How work happens here

Every change runs the same loop. Each step ends on a condition you can observe,
not a feeling of being finished.

### 1. Frame the change

Read the request, restate the user-visible outcome in one sentence, and find the
files that own it. Completion: you can name the screens and files the change
touches.

### 2. Build it in the repo

Write the code, the interface strings (`tr()` plus the French entry), the docs
(`README.md`, `PARITY.md`), and a test when the behaviour is testable.
Completion: the change set is describable in one commit message.

### 3. Prove it through CI

Local Flutter and Android SDKs are absent on purpose: the answer to "does it
build" comes from Actions, never from a local `flutter build`. Push and wait.
Completion: `analyze-and-test` and `android-build` are green on the exact SHA you
will ship.

CI stops at the first gate it reaches — format, then analyze, then test — so the
failing step names the gate. Fix the gate, not the symptom. When the format gate
fails, the repository already has a way to produce the formatted result; do not
hand-align code to guess it.

### 4. Read the failure before reacting

Open the failing step, not the whole log. `Build Android App Bundle` fails
intermittently on the runner while `Test` passes: retry it once before treating
it as a code defect. A red gate on a dependency bump is evidence about the bump,
not about the app.

### 5. Ship

For a requested dev release, push an annotated `dev-<short SHA>` tag at the green
commit. Reserve numbered tags for explicitly requested versioned releases. `release-all-abis.yml` and `release-bundle.yml` then
publish a pre-release. Completion: the release carries all five assets — four
APKs and the `.aab`.

Never tag a SHA whose CI is red. The tag is the claim that this exact tree was
verified.

### 6. Write the notes

Add `docs/releases/<tag>.md` from the shipped diff and push;
`.github/workflows/release-notes.yml` applies it to the release. Write for the
person upgrading: what changed, what to look at, what stayed the same, and the
versionCode. The auto-generated changelog line is never the finished state.

### 7. Close

Report what shipped with the numbers that prove it: version, tag SHA, CI run
numbers, asset list. If a step was worked around, say which and why.

## Rules that hold at every step

- **Client only.** The Scrob server and its API are fixed. Solve the issue in
  this app; if it genuinely cannot be done here, say so plainly and stop.
- **Green before ship.** A release claim is only as strong as the CI run on its
  SHA.
- **Writes go through Actions.** A session may hold no GitHub credential for
  merging, dispatching, or editing a release. The mechanism is a short-lived
  workflow triggered by your own push that performs that one action with the
  default token, then is deleted in the same session — and you say so in the
  report. It carries out the instruction you were given; it never widens scope,
  skips a check, or touches secrets.
- **Secrets stay local.** Server URLs, machine paths and tokens belong in
  `.skills/local/`, which is gitignored; the tracked skills stay shareable.
- **Dependencies.** For a Dependabot pull request: read the bump, confirm CI on
  its head is green, merge it, then ship when the user asks for a release.
- **Commits speak for themselves.** `type: summary` (feat, fix, style, ci, docs,
  chore), with a body that says why the change exists.
- **Docs are part of the change**, not a follow-up: the README feature list, the
  parity table, and the release notes move with the code.

## Agent skills

### Issue tracker

Issues and specs live as GitHub issues in `driftywinds/scrobr`, using the `gh`
CLI. See `docs/agents/issue-tracker.md`.

### Triage labels

The five canonical triage roles use their default label strings. See
`docs/agents/triage-labels.md`.

### Domain docs

Single-context: one `GLOSSARY.md` at the repo root plus `docs/adr/`. See
`docs/agents/domain.md`.
