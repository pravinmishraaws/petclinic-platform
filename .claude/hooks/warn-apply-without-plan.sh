#!/usr/bin/env bash
# Hook: warn-apply-without-plan.sh (PreToolUse on Bash)
# Purpose: Warns when running 'terraform apply' without a saved plan file.
# Why: Running 'terraform apply' without a plan can make unexpected changes.
#      The safe workflow is: plan -out plan.out → review → apply plan.out.
#      This hook doesn't block — it escalates to ask the user for confirmation.
# How: Checks if 'terraform apply' or 'terragrunt apply' is run without
#      a .out plan file argument. If so, prints a JSON "ask" decision to stdout
#      and exits 0. Exit code 1 would not ask: Claude Code treats it as a
#      non-blocking error and runs the command anyway.

set -euo pipefail

INPUT=$(cat)

# Ask the user to confirm. Reads the reason from stdin.
# Only this JSON may go to stdout, or Claude Code cannot parse the decision.
ask_user() {
  jq -Rs '{
    hookSpecificOutput: {
      hookEventName: "PreToolUse",
      permissionDecision: "ask",
      permissionDecisionReason: .
    }
  }'
  exit 0
}

COMMAND=$(echo "$INPUT" | jq -r '.tool_input.command // empty')

if [ -z "$COMMAND" ]; then
  exit 0
fi

# Check for terraform/terragrunt apply
# TF_CMD also allows global options before the subcommand, e.g. 'terraform -chdir=DIR apply'
TF_CMD="(terraform|terragrunt)(\s+-([^[:space:]\"']|\"[^\"]*\"|'[^']*')+)*"
if echo "$COMMAND" | grep -qE "${TF_CMD}\s+apply"; then
  # Check if a plan file is provided (*.out or *.tfplan)
  if echo "$COMMAND" | grep -qE 'apply\s+.*\.(out|tfplan)'; then
    # Plan file provided — this is the safe workflow, allow it
    exit 0
  fi

  # Check for -auto-approve flag (extra dangerous without a plan)
  if echo "$COMMAND" | grep -qE '\-auto-approve'; then
    ask_user <<'EOF'
WARNING: 'terraform apply -auto-approve' without a saved plan is risky.

Recommended safe workflow:
  1. terraform plan -out plan.out
  2. Review the plan output
  3. terraform apply plan.out

Using -auto-approve skips the confirmation prompt AND uses no saved plan.
EOF
  fi

  # No plan file — warn and ask for confirmation
  ask_user <<'EOF'
WARNING: Running 'terraform apply' without a saved plan file.

Recommended workflow:
  1. terraform plan -out plan.out
  2. Review the plan
  3. terraform apply plan.out

Proceeding without a plan means Terraform will re-plan at apply time,
and the changes may differ from what you reviewed.
EOF
fi

exit 0
