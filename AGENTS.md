# Agent instructions

Instructions for AI coding agents working in this repository. `CLAUDE.md` imports this file, so Claude Code
follows it too.

## Documentation

`docs/` is the published, human-written documentation (VitePress, deployed to GitHub Pages). The README is
human-written too.

- Don't write new pages or sections in `docs/` or the README. When a change needs documentation, tell the
  user what's missing and who it's for, and ask them to write it.
- You may fix factual references in `docs/` and the README that your change made wrong: file paths, values
  keys, commands. Mention each fix in the PR description.
- If your change makes a section wrong in a way that needs rewriting, list it in the PR description instead
  of rewriting it.

## Design notes and plans

Write AI-generated specs, plans and design notes to `.agents/`, never to `docs/`:

- specs: `.agents/specs/YYYY-MM-DD-<topic>-design.md`
- plans: `.agents/plans/YYYY-MM-DD-<feature>.md`

This overrides any tool or skill's default location, such as `docs/superpowers/`.

The files in `.agents/` record what was planned on the date in their names. Don't edit old ones to match
the current code. Write a new one instead.
