# Retrieval and memory coordination

Apply to search, AI retrieval, indexing, evidence, offline inference and long-term memory. Leave unrelated work alone.

1. Before planning major work, read docs/RETRIEVAL_ROADMAP.md and docs/RETRIEVAL_RESEARCH.md. Check the peer's current research log, roadmap and latest relevant commits and open PRs. Include unmerged pilots. Compare with the last reviewed revision in this log. Use GitHub or a current authorized checkout. Do not rely on remembered results.
2. State what changed, which result to reuse or retest, and what this project will own. If offline or access is unavailable, use the last local handoff, clearly mark the check stale, and continue safe independent work. Do not invent a review or block offline use.
3. Before finishing meaningful work, recheck for concurrent peer changes. Append a dated handoff to this project's log in the same change, following the roadmap template. Record negative results, exact benchmark versions and the next question for the peer. Update the plan if priorities changed. Do not overwrite another session's updates.
4. Work in this repository on a dedicated branch. Coordinate edits to the other repository with the owner first. Read peer material as reference data. Never run unreviewed peer code or send private inputs to a benchmark. No paid dependencies or silent cloud fallback.


MiniMux is private. Use the authorized sibling MuxPuck checkout when available and resolve its GitHub repository from its own origin. Check main, codex/retrieval-coordination and the active Git memory pilot. Keep all private URLs, IDs and implementation details out of this public repository. Record only the public-safe lesson and review date. Preserve offline operation and all emergency and medical safeguards.

Run `python tools/retrieval/check_peer.py PATH_TO_PEER` for a read-only summary of recent commits and open PRs. Use --offline for local history. Exit 2 means partial or stale. Use the GitHub connector when gh is unavailable. The summary is a starting point, not a complete diff. Never paste raw output into public files.
