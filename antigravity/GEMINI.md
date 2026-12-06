# Global Agent Rules

## Always Check CI After Pushing

After running `git push` in any repository that has CI workflows (for example `.github/workflows/*.yml`):

1. Identify the triggered CI run for the pushed commit (e.g. `gh run list --commit <sha> --limit 1` or `gh run list --limit 1`).
2. Watch or wait for the run to complete (e.g. `gh run watch <run-id> --exit-status`) before declaring the push done.
3. If any job fails, inspect the failure logs (`gh run view <run-id> --log-failed`), report the root cause clearly, and fix or propose a fix rather than leaving CI red.
4. Only skip this check if the repository has no CI configured or the user explicitly asks not to wait.

## Long-Term Cross-Session Memory (Obsidian `AI-memory`)

Long-term, cross-session memories live in the user's Obsidian vault under `AI-memory/`:

- **Location**: `$OBSIDIAN_VAULT/AI-memory` if set, otherwise `~/Documents/MJS-Obsidian-Vault/AI-memory` (fallbacks: `~/Vaults/MJS-Obsidian-Vault/AI-memory`, `~/MJS-Obsidian-Vault/AI-memory`, `~/AI-memory`).
- **When to read**: Check existing notes in `AI-memory/` before re-diagnosing recurring hardware, home-lab, OS, or tooling issues, or when the user references prior decisions/setups.
- **When to write or update**: Save durable, high-signal facts worth preserving across sessions and tools (root-cause diagnoses, non-obvious fixes, infrastructure/network topology, standing conventions) — either when the user asks or after solving a nontrivial recurring fault. Avoid noisy or ephemeral session scratch notes because OpenCode loads every `AI-memory/*.md` file into new sessions.
- **Note conventions**: Match the existing folder style — descriptive `<Topic> - <specifics>.md` filename, plain Markdown (no YAML frontmatter), opening with a dated lead sentence (`Created YYYY-MM-DD.` or `Diagnosed YYYY-MM-DD.`), and concise structured sections. Update an existing note in place when extending the same topic rather than creating duplicates.
