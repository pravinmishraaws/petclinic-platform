#!/usr/bin/env bash
# Hook: block-dangerous-rm.sh (PreToolUse on Bash)
# Purpose: Blocks 'rm -rf' on critical infrastructure directories.
# Why: Accidentally deleting terraform/, k8s/, or .github/ means
#      losing all infrastructure code. Git can recover it, but the blast radius
#      of an accidental 'rm -rf terraform/' is too high to leave unguarded.
# How: Checks if the command contains 'rm' with force/recursive flags targeting
#      protected directories. Exits 2 to deny execution.

set -euo pipefail

INPUT=$(cat)

# Claude Code reads the reason for a block or warning from stderr, so print messages there
exec 1>&2
COMMAND=$(echo "$INPUT" | jq -r '.tool_input.command // empty')

if [ -z "$COMMAND" ]; then
  exit 0
fi

# Protected directories — these contain all our infrastructure code
PROTECTED_DIRS="terraform k8s helm helm-values .github docs scripts .claude"

# Match 'rm' only as a whole command word, so the "rm" at the end of 'terraform'
# (e.g. 'terraform -refresh-only') is not mistaken for a delete. '/bin/rm' still matches.
RM_WORD='(^|[^[:alnum:]_.-])rm'

# Split chained commands (; & |) onto separate lines. grep checks line by line, so
# each rm is judged on its own flags and targets, not those of a neighbouring command.
SEGMENTS=$(echo "$COMMAND" | tr ';&|' '\n\n\n')

# Check for rm with force/recursive flags anywhere in its arguments
# (-rf, -fr, -R, -r -f, -v -rf, --recursive, etc.)
RM_LINES=$(echo "$SEGMENTS" | grep -E "${RM_WORD}\s+(.*\s)?(-[a-zA-Z]*[rRf][a-zA-Z]*|--recursive|--force)([[:space:])]|$)" || true)

if [ -n "$RM_LINES" ]; then
  for dir in $PROTECTED_DIRS; do
    # Check if the rm command targets a protected directory
    # Match: terraform, ./terraform, terraform/, "terraform", {terraform,docs}, etc.
    if echo "$RM_LINES" | grep -qE "${RM_WORD}\s+(.*[[:space:]/\"'{,])?\.?/?${dir}([[:space:]/\"'},)*]|$)"; then
      echo "BLOCKED: Cannot 'rm -rf' the '${dir}/' directory."
      echo ""
      echo "This directory contains critical infrastructure code."
      echo "If you need to remove specific files, delete them individually."
      echo "If you need to reset the directory, use 'git checkout -- ${dir}/'."
      exit 2
    fi
  done
fi

# Allow all other commands
exit 0
