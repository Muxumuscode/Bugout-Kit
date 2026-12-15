# Bugout Kit: rules for every change

## The app manual is part of every change
`mux/web/manual.md` is what Ask Bugout (the offline AI, on every PC, drive and phone) reads to help people use the app. The AI's main job is helping people find their way around an app this big, so the manual must always match the app.

- Any change a user could notice (a screen, button, text, download, tool, setting, the phone app, what the PC app does) updates `manual.md` **in the same commit**.
- A new feature gets its own `## ` section, ending with `Words:` lines in English and Spanish (the words people would ask with). Ask finds sections by those words and the title.
- A removed or renamed feature is removed or renamed in the manual too. Never leave the manual describing something the app no longer does.
- If `drive/AI/webui/kb.md` states the same fact, fix it there too.
- Check that a sample question finds the section: in the app's page, `manualEvidence('your question')` returns it.

The commit check enforces this (`.githooks/commit-msg`; turn it on once per clone with `git config core.hooksPath .githooks`). A commit that changes app files without `mux/web/manual.md` is refused, unless its message has a line `Manual: unchanged (<reason>)`. Use that only for changes nobody can see (a refactor, a build script, a test tool).

## Other rules
- `mux/web/index.html` uses CRLF line endings: edit with a script that keeps them.
- `mux/pc/*.ps1` must stay ASCII with LF endings and run on Windows PowerShell 5.
- Test every screen's buttons with stand-in data before a release.
- Never put personal details in this repository: it is public.
