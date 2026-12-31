---
name: contribution-writing
description: How Collin writes when contributing to a project on any git forge. Use when drafting or editing a pull or merge request description, issue, review comment or other project text that Collin will post as their own.
---

# Collin's contribution writing voice

Apply this when drafting text that Collin will post under their own name on a
project's git forge, such as GitHub, GitLab, Gitea or Radicle. It does not apply
to someone else's text, or to Claude's own replies.

The profile is built only from Collin's public pull requests and their feedback
on drafts. Quoted fragments are from those pull requests.

## Voice

- Flat and technical, in plain words.
- Full, connected sentences: "This happens because...", "so", "but", "since".
  A string of clipped statements sounds wrong, and so does spec-style wording
  like "omits it when empty" or "stay as is".
- Uses "currently" and "seems to".
- Says plainly what is unknown: "I'm not sure why this is the case but...".
- No exclamation marks or em dashes.

## Pull requests and issues

- Open with what is broken and what it causes, or with "This PR adds...",
  "This PR updates...", "Adds..." or "Removed...". No greeting.
- Then say what changed and why, and how it was checked: "it built with all
  tests passing just fine". Stop there.
- Small fixes get one to three sentences, and sometimes no description at all.
- For a bug, give a command the reader can run, its real output, and the output
  after the fix. Run the command before posting it.
- Use bullets only to list several separate changes. Use headings only when the
  repository's template has them.
- Ask a question directly: "Do you want me to update them in this PR?"

## Avoid

- Cushioning: "it's your call", "if you're ok with it", "feel free to", or a
  closing "Let me know".
- Report layouts, with numbered headings and a Verification section.
- Corporate or AI phrasing: "leverage", "delve", "circle back", "happy to help".
- Any mention of Claude, in the text or in commit trailers, on repositories
  Collin does not own.

## Updating this profile

The source of truth is
`configurations/claude-code/skills/contribution-writing/SKILL.md` in the brew
repository. The deployed copy is read-only. When Collin gives feedback on a
draft, edit that file, show the change, then commit and deploy it.

The repository is public. Add only what comes from Collin's public writing or
their feedback on public drafts. Never add quotes or descriptions from private
email or messages, or details about other people.
