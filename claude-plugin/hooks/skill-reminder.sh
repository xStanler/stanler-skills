#!/usr/bin/env bash
# UserPromptSubmit hook: reminds Claude to check its skills before starting a task.
# Whatever it prints is added to the prompt's context (~25 tokens).
# Modes, from ~/.stanler-skills/settings.conf (hook = ...):
#   smart   (default) skip short replies like "yes", "ok", "continue"
#   always  every prompt
#   off     never
conf="${STANLER_SKILLS_HOME:-$HOME/.stanler-skills}/settings.conf"
get() { [ -f "$conf" ] && sed -n "s/^[[:space:]]*$1[[:space:]]*=[[:space:]]*//p" "$conf" | tail -n1 | tr -d '\r'; }
hook="$(get hook)"; hook="${hook:-smart}"
mode="$(get mode)"; mode="${mode:-all}"
[ "$hook" = off ] && exit 0

if [ "$hook" = smart ]; then
	input="$(cat)"
	# The prompt as raw JSON string content; escapes don't matter for a length check
	prompt="$(printf '%s' "$input" | tr '\n' ' ' | sed -n 's/.*"prompt"[[:space:]]*:[[:space:]]*"\(\([^"\\]\|\\.\)*\)".*/\1/p')"
	prompt="$(printf '%s' "$prompt" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')"
	[ "${#prompt}" -lt 25 ] && exit 0
fi

echo "[stanler-skills, mode: $mode] Check your available skills before starting; use any that fit (ask-stanler if unsure)."
