# NAT Directory Guide

This guide is copied to `.agents/NAT/AGENTS.md` by the NAT structure initializer. It explains where NAT-managed records belong in a package or project.

Apply the central NAT settings as documented in `nanos-agent-tools/Config.md`. If not already loaded in this session, read that file and run `python3 nanos-agent-tools/scripts/nat-config.py --sources`. Reuse settings across skills, packages, and projects; refresh only when `nanos-agent-tools/Config.json` changes. These settings control record output, Git, `gh`, client testing, lint, and tests.
 
### Multi-Repository Workspaces & Direct Tool Invocations
Nanos World workspaces consist of multiple independent Git repositories (e.g. `Packages/<pkg>/`, `nanos-agent-tools/`, `nanos-middleware/`). Because Git operations are direct command invocations (`git status`, `git commit`), always execute Git commands with working directory set to the target repository root, never the top-level server directory. For validation tools such as `npx nanos-lint check .`, note that runs on 50+ Lua files take approximately 8–15 seconds; use adequate runner wait times or stream output via shell redirection (`> /tmp/lint-report.txt 2>&1`) when analyzing diagnostics.

## Directory Layout

The `.agents/NAT/` directory is the root for all NAT-managed documentation and workflow records.

Every initialized NAT directory contains:

- `AGENTS.md`: this guide, copied from the installed NAT version. The initializer warns if it differs from the source and preserves it unless `--replace-managed-files` is selected. Keep package/project custom instructions in `rules.md`.
- `NAT-VERSION`: the version of `nanos-agent-tools` used to initialize or explicitly accept the directory structure.
- `issues/`: imported GitHub issues and their index when enabled.
- `reviews/`: enabled review reports and indexes.
- `evidence/`: artifacts mirroring enabled record directories, with an `INDEX.md` in every evidence directory, including the root.

Package NAT directories may also contain:

- `Specification.md`, `rules.md`, `limitations.md`, and `workarounds.md` when enabled.
- `tasks/` and `plans/` when enabled.
- `wiki/` for agent information, notes, and additional documentation for agents when enabled.
- `reviews/bugs/`, `reviews/code/`, `reviews/perf/`, `reviews/security/`, `reviews/architecture/`, and `reviews/tasks/`.

Project NAT directories may also contain:

- `Idea.md`, `Project.md`, `Specification.md`, and `rules.md`.
- `packages/` for package specifications and the project package index.
- `dependencies/` for the project dependency index and `development-order.md` for development phases.
- `reviews/architecture/` for project-wide architecture reviews.
- `BOARD.md` for the configured centralized tables of open tasks, plans and review reports.

Use the package's own `.agents/NAT/` for package-specific work. Use the project root's `.agents/NAT/` for multi-package project records. Keep source code and human-facing package documentation in their normal package locations. Detailed developer documentation belongs in `<package-root>/docs/wiki/`.

## Task Planning State

`files.write_plans` defaults to true: maintain implementation plan files and their index when planning is enabled. `board.track.plans` defaults to false: the board shows planning through the task's Planned state and omits separate plan rows. These switches are independent. If plan-file output is explicitly disabled, retain the approach in task Guidance or enabled issue/UI context instead.

## Evidence Storage and Indexes

Store the evidence needed to support acceptance criteria, planning decisions, review findings and their resolutions under `evidence/`. Mirror the owning Markdown file's directory relative to the NAT root: `tasks/001-example.md` uses `evidence/tasks/`, `plans/001-example-plan.md` uses `evidence/plans/`, and `reviews/code/002-example.md` uses `evidence/reviews/code/`. Root records such as `Specification.md` use `evidence/` directly. Project records follow the same rule, including `evidence/packages/` and `evidence/dependencies/`. The initializer mirrors enabled nested record directories and parent directories such as `reviews/`; it excludes the agent `wiki/` tree, never mirrors `evidence/` inside itself, and does not follow directory symlinks. After creating a new record directory, rerun the initializer to create its evidence counterpart.

Keep artifacts directly in the matching evidence directory. Use filenames starting with the related record ID (or filename stem for unnumbered records), followed by the finding/criterion and capture purpose, for example `002-B001-reproduce.lua`, `001-red.log`, `001-green.log` or `001-client-result.png`. Useful evidence includes runnable Lua reproductions, focused failing and passing test logs, runtime logs, benchmark output, screenshots and other artifacts required by the record. Retain the original TDD failure and later passing output separately; never fabricate missing historical evidence or describe an unexecuted check as a pass. Evidence probes do not replace persistent regression tests in the source tree or authorize tests/runtime operations disabled by configuration.

Maintain the local `INDEX.md` whenever artifacts are added, renamed or removed. Each row contains the file name linked to the artifact and the related Markdown ID linked to its owning record. The directory supplies the record type; do not add a Type column. For unnumbered records use their filename stem as the ID. In `evidence/reviews/code/INDEX.md`, for example:

```markdown
| File | Related Markdown ID |
| --- | --- |
| [002-B001-reproduce.lua](002-B001-reproduce.lua) | [002](../../../reviews/code/002-example.md) |
| [002-B001-failing.log](002-B001-failing.log) | [002](../../../reviews/code/002-example.md) |
```

Cite each relevant artifact by its exact filename and relative Markdown link at the claim it supports: in the plan Execution Report, review criterion/finding, remediation point, or Resolution Verification row. An index entry alone is insufficient. Explain the command or capture steps, execution side/environment, code revision, observed result and limitations needed to interpret it. Reuse existing evidence through relative links when several records rely on it, keeping the artifact indexed against its original owner. Preserve historical failures and dated verification captures when adding later evidence; avoid unrelated full logs and sensitive data.

Evidence follows the owning record's existing configuration: `files.enabled`, the applicable `files.write_*` switch, and for reviews `files.write_reviews` plus `files.review_types.*`. Root-record evidence uses that record's specification/rules/research/project or limitations/workarounds gate. There is no separate evidence setting. If no plan is written, no plan evidence is required or written; task or review evidence can still be required by enabled records. Do not create orphan artifacts for UI-only records or bypass disabled output by choosing another evidence directory. The initializer skips disabled categories and preserves their existing evidence and indexes. Board tracking switches do not control evidence.

The initializer creates missing empty evidence indexes and preserves existing ones. Agents maintain index rows and record links; initialization does not infer artifact ownership or replace local content.

## Review Resolution Records

Review history and current state are separate. After `address-review` records corrections, use `review-resolutions` to independently verify original finding IDs, append Resolution Verification sections and reconcile current source indexes. It invokes `read-code-context`; no additional numbered task review is required for the verification batch. Original Issues Found stays fixed; Issues Left includes open or unverified findings. After owning findings close, incomplete implementation uses WIP and resumes through `code-task`; missing required evidence alone keeps Reviewed. Record remaining criterion IDs and missing behavior in the existing task/plan. Task/plan Done also requires supported acceptance criteria and closed owning reviews. Apply the original review-type and record write gates, then synchronize the selected project board. See `nanos-agent-tools/docs/review-resolution-rules.md`.

## Feedback References

When effective `nanos_feedback.search_feedback` is enabled, use the configured feedback framework to find existing tickets before citing engine limitations or workarounds. Cite verified portal URLs, or a relative link to an existing local/pending report when no portal ticket covers it. Local links depend on the workspace layout. Respect file/write switches and the initializer/version check when replacing those links after successful uploads; see `nanos-agent-tools/Config.md` for the search and reference synchronization workflow.

## Deliver the Requested Result

Write repository artifacts for their future readers, using the original requirement and final state. Treat corrections as constraints on the result, not text to repeat: remove what the user asked to remove from the requested location; do not relocate it or add notes that it was removed. Do not add chat references, draft history, apologies, or AI self-reference to comments, docstrings, names, test descriptions, documentation, commit messages, or PR text. Add comments only for durable rationale, invariants, constraints, or behavior that future maintainers need. Keep the final handoff concise and focused on the result, validation, and material caveats.

## Initialize Before Writing

From the Nanos server workspace root, run the initializer before creating or changing NAT-managed files:

```sh
python3 nanos-agent-tools/scripts/ensure-docs-structure.py \
  Packages/<package-name>/.agents/NAT --kind package

python3 nanos-agent-tools/scripts/ensure-docs-structure.py \
  Projects/<project-name>/.agents/NAT --kind project
```

When `files.enabled` is false, the initializer leaves the target unchanged. Otherwise it creates a missing target directory, creates enabled structure folders and package templates, and copies this guide to `AGENTS.md` when that file is absent. It preserves existing documentation and local `AGENTS.md`.

If `NAT-VERSION` differs from the installed `nanos-agent-tools/VERSION`, the initializer makes no changes and reports that the directory needs migration. Use `/nat-migration` to inspect the versioned migration guides, migrate the package or project, and then rerun the initializer. `--force` / `-f` only accepts the current version marker; it does not migrate files and is allowed only when the installed NAT version contains `-dev`.

## Refresh Managed Guidance

The initializer compares managed guidance (`AGENTS.md`) with `docs/NAT/NAT-DIR-AGENTS.md` and warns on differences while preserving existing content. Use `--replace-managed-files` to replace differing guidance with the installed NAT version, overwriting local edits. This option preserves editable records (limitations, workarounds, boards, and indexes), respects `files.enabled`, and does not bypass NAT version checks.

Keep package/project custom instructions in `rules.md` so replacing managed guidance preserves those rules.

## Project Board Synchronization

When `board.enabled`, `files.enabled` and `files.write_project_records` permit output and a project is selected, refresh its `BOARD.md` after source record/index updates using `python3 nanos-agent-tools/scripts/nat-board.py` (or `--project <project-nat-dir>` for the explicit target). Follow `nanos-agent-tools/Config.md` for package scope, tracked types, removal statuses and chronology. The initializer creates a missing empty board; synchronization fills it once the package index exists. Source indexes define statuses; update those first. Board maintenance may change only the board, not project package states or source records. Skip when no project is selected.

## Review States

Review reports and indexes use Pending for findings needing remediation, Awaiting Resolution when all remaining findings have corrections ready for independent verification, and Done after closure. Mixed remediation and verification work stays Pending; failed fixes return to Pending. Awaiting Resolution does not reduce Issues Left or close owning tasks/plans. Follow the review state rules in `nanos-agent-tools/docs/review-resolution-rules.md`.
