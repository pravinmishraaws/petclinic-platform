# Bug Log

**Last Updated:** 2026-12-15

**Purpose:** Record of the bugs found in this repo, their causes, and how each was fixed and verified. Open bugs stay listed until they are fixed.

## Table of Contents

- [Summary](#summary)
- [Fixed](#fixed)
- [Open](#open)
- [How to add an entry](#how-to-add-an-entry)

## Summary

| ID | Bug | Area | Ticket | Found | Status |
|----|-----|------|--------|-------|--------|
| [BUG-001](#bug-001-rm-hook-blocks-harmless-terraform-commands) | `rm` hook blocks harmless commands | Claude hooks | PETPLAT-002 | 2026-12-15 | Fixed 2026-12-15 |
| [BUG-002](#bug-002-safety-hooks-do-not-run-from-subfolders) | Safety hooks do not run from subfolders | Claude hooks | PETPLAT-002 | 2026-12-15 | Fixed 2026-12-15 |
| [BUG-003](#bug-003-destroy-hook-misses-terraform--chdir) | Destroy hook misses `terraform -chdir=... destroy` | Claude hooks | PETPLAT-002 | 2026-12-15 | Fixed 2026-12-15 |
| [BUG-004](#bug-004-rm-hook-misses-some-forms-of-rm--rf) | `rm` hook misses some forms of `rm -rf` | Claude hooks | PETPLAT-002 | 2026-12-15 | Fixed 2026-12-15 |
| [BUG-005](#bug-005-blocked-commands-show-no-reason) | Blocked commands show no reason | Claude hooks | PETPLAT-002 | 2026-12-15 | Fixed 2026-12-15 |
| [BUG-006](#bug-006-eks-api-allowlist-has-an-out-of-date-ip) | EKS API allowlist has an out-of-date IP | Terraform (dev, prod) | PETPLAT-12 | 2026-12-15 | Fixed 2026-12-15 |
| [BUG-007](#bug-007-two-mcp-servers-do-not-start) | Two MCP servers do not start | Local setup | - | 2026-12-15 | Fixed 2026-12-15 |
| [BUG-008](#bug-008-apply-warning-does-not-ask-for-confirmation) | Apply warning does not ask for confirmation | Claude hooks | PETPLAT-002 | 2026-12-15 | Open |
| [BUG-009](#bug-009-helm-rules-use-the-wrong-aws-account) | Helm rules use the wrong AWS account | Claude rules | - | 2026-12-15 | Fixed 2026-12-15 |

## Fixed

### BUG-001: rm hook blocks harmless Terraform commands

- **Symptom:** A read-only `find` command containing `.terraform -prune` was blocked as if it were `rm -rf`.
- **Cause:** The pattern in `.claude/hooks/block-dangerous-rm.sh` looked for `rm` anywhere, so it matched the last two letters of `terraform`, and `-prune` looked like a force/recursive flag.
- **Fix:** Both patterns in the hook now match `rm` only as a whole word. `/bin/rm` and `sudo rm` still match.
- **Verified:** 16 sample commands passed to the hook as text: 6 harmless ones allowed, 10 forms of `rm -rf` on protected folders blocked.

### BUG-002: Safety hooks do not run from subfolders

- **Symptom:** With the session in `terraform/modules/`, a command containing the text `terraform destroy` was not blocked.
- **Cause:** `.claude/settings.json` called all six hooks by relative path (`bash .claude/hooks/...`), which only exists from the repo root.
- **Fix:** All six now use `bash "$CLAUDE_PROJECT_DIR"/.claude/hooks/...`.
- **Verified:** The same harmless `echo` test, run from `terraform/modules/`, was allowed before the fix and blocked after it. Tested live with `block-destroy.sh`; the other five use the same path format.

### BUG-003: Destroy hook misses terraform -chdir

- **Symptom:** `block-destroy.sh` allowed `terraform -chdir=terraform/environments/dev destroy`.
- **Cause:** The pattern expected `destroy` straight after `terraform`, with no options in between. `warn-apply-without-plan.sh` had the same gap for `apply`.
- **Fix:** Both hooks now allow for options between `terraform` (or `terragrunt`) and the subcommand.
- **Verified:** Sample commands with and without `-chdir` passed to both hooks as text, plus a live test with a harmless `echo`, which was blocked.

### BUG-004: rm hook misses some forms of rm -rf

- **Symptom:** `block-dangerous-rm.sh` allowed `rm -rf "terraform"`, `rm -rf terraform;` and `rm -v -rf terraform`. This was already the case before the BUG-001 fix.
- **Cause:** The pattern did not handle quotes or `;` next to the folder name, or another flag before `-rf`.
- **Fix:** The hook now handles quotes, braces, `-R`, and flags in any position. It also checks each command in a chain separately, so `rm -f /tmp/x; ls docs` is no longer blocked by mistake.
- **Verified:** 29 sample commands passed to the hook as text (9 allowed, 20 blocked, all as expected), plus a live test with a harmless `echo`, which was blocked.
- **Limit:** The hook matches command text, so it cannot catch every way to delete files, such as a path held in a variable or `find -delete`.

### BUG-005: Blocked commands show no reason

- **Symptom:** A blocked command showed only "No stderr output", not the hook's explanation.
- **Cause:** The four blocking hooks and `warn-apply-without-plan.sh` printed their messages to stdout, but Claude Code reads the reason from stderr.
- **Fix:** All five now send their messages to stderr (`exec 1>&2`).
- **Verified:** Every blocked or warned sample command printed its message to stderr only. Live blocks from `block-destroy.sh` and `block-dangerous-rm.sh` now show the full reason.

### BUG-006: EKS API allowlist has an out-of-date IP

- **Symptom:** `kubectl` would have timed out after an apply in dev or prod. Neither EKS cluster was deployed yet.
- **Cause:** `eks_endpoint_public_access_cidrs` in both `terraform.tfvars` files did not include the operator's current public IP.
- **Fix:** Set the current IP as a `/32` in `terraform/environments/dev/terraform.tfvars` and `terraform/environments/prod/terraform.tfvars`. These files are not committed, so each operator sets their own.
- **Verified:** `terraform plan` in dev and prod shows the new IP in `public_access_cidrs`, with nothing to change or destroy.
- **If it happens again:** The IP can change at any time. Check it with the command below before each apply, and update both files if it differs.

```bash
curl -s https://checkip.amazonaws.com
```

### BUG-007: Two MCP servers do not start

- **Symptom:** `awslabs.terraform-mcp-server` and `awslabs.aws-pricing-mcp-server` fail with "Executable not found in $PATH: uvx".
- **Cause:** Two separate problems:
  1. `uv` is installed in `~/.local/bin`, but Claude Code was started from a shell opened before that folder was added to the `PATH`. This affects both servers.
  2. Every version of `awslabs.terraform-mcp-server` has been yanked from PyPI, replaced by `hashicorp/terraform-mcp-server`. This server fails even when `uvx` is found.
- **Fix:**
  1. Restarted Claude Code from a shell with `~/.local/bin` on the `PATH`.
  2. `.mcp.json` now runs `hashicorp/terraform-mcp-server:1.4.1` in Docker, limited to the read-only `registry` toolset. References are updated in `CLAUDE.md`, `docs/jira-backlog.md` and `.claude/settings.local.json`.
  3. Docker is now reachable from Ubuntu. Docker Desktop must be running for the `terraform` server to start.
- **Verified:** Both servers connect in Claude Code and answered a live lookup: the latest AWS provider version from `terraform`, and the `t4g.small` price in us-east-1 from the pricing server.
- **Before enabling the `terraform` toolset:** Review `block-mcp-destroy.sh` and its matcher in `.claude/settings.json`. They only cover the old server's tool names. The `registry` tools cannot run Terraform, so no change is needed now.

### BUG-009: Helm rules use the wrong AWS account

- **Symptom:** The ECR registry addresses in `.claude/rules/helm.md` pointed to an AWS account that is not this project's. Helm values written from them would have failed to pull images.
- **Cause:** The account number did not match the one that holds the Terraform state and the ECR registry.
- **Fix:** Both addresses now use this project's account.
- **Verified:** The number matches `aws sts get-caller-identity`, and the old one no longer appears in the repo except in Git history.

## Open

### BUG-008: Apply warning does not ask for confirmation

- **Symptom:** In a live test, a harmless `echo` containing `terraform apply` ran without a prompt or a visible warning, although the hook matches that text and exits 1.
- **Cause:** `warn-apply-without-plan.sh` uses exit code 1 to "ask the user", as PETPLAT-002 specifies, but Claude Code treats exit code 1 as a non-blocking error and runs the command.
- **Proposed fix:** Return a JSON decision of `"permissionDecision": "ask"` with exit code 0, and update the 3-tier model wording in PETPLAT-002 to match.

## How to add an entry

1. Use the next free `BUG-` number and add a row to the [Summary](#summary).
2. Add the entry under [Open](#open) using the template below.
3. When it is fixed, move it to [Fixed](#fixed), replace **Proposed fix** with **Fix** and **Verified**, and update the summary row and the Last Updated date.

```markdown
### BUG-{number}: {short title}

- **Symptom:** {what went wrong}
- **Cause:** {why it happened, with file paths}
- **Proposed fix:** {what should change}
```
