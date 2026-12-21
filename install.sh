#!/usr/bin/env bash
# stanler-skills for macOS and Linux: a grouped agent skill pack with modes.
# Fresh machine:
#   curl -fsSL https://raw.githubusercontent.com/xStanler/stanler-skills/master/install.sh | bash
# Or, from a clone:
#   ./install.sh
#
# Skills are fetched from their original repos at the commits pinned in skills.lock,
# kept in ~/.stanler-skills/store, and linked into each agent's skills folder.
# A mode decides which groups are linked, so agents only see that mode's skills.
#
# After the first install, the `stanler-skills` command runs this script from anywhere:
#   stanler-skills                 sync: pull the pack, fetch changed skills, relink
#   stanler-skills --update        the same, and ask again: groups, agents, reminder
#   stanler-skills mode [name]     show or switch the mode
#   stanler-skills --list          groups, skills, what's installed and visible
#   stanler-skills --uninstall     remove the pack (asks what)
#   stanler-skills --help
#
# No questions (scripts, CI):
#   STANLER_SKILLS_GROUPS=all or planning,video,...   STANLER_SKILLS_SKIP=hackathon,caveman
#   STANLER_SKILLS_AGENTS=all or claude,codex,cursor,gemini
#   STANLER_SKILLS_HOOK=smart, always or off
#   STANLER_SKILLS_VAULT=folder of the memory vault (default ~/Vault)   STANLER_SKILLS_OBSIDIAN=off to skip installing Obsidian

set -euo pipefail

CMD=sync MODE_ARG="" SHOW_ONLY=""
while (($#)); do
	case "$1" in
		-u | -update | --update) CMD=update ;;
		-uninstall | --uninstall) CMD=uninstall ;;
		-l | -list | --list) CMD=list ;;
		-h | -help | --help) CMD=help ;;
		-show | --show) SHOW_ONLY=1 ;;
		mode | -mode | --mode)
			CMD=mode
			if (($# > 1)) && [[ "$2" != -* ]]; then MODE_ARG="$2"; shift; fi ;;
		*) echo "Unknown option: $1 (try --help)"; exit 1 ;;
	esac
	shift
done
[[ -n "${STANLER_SKILLS_UPDATE:-}" && "$CMD" == sync ]] && CMD=update

if [[ "$CMD" == help ]]; then
	cat <<'HELP'
stanler-skills: a grouped agent skill pack with modes

  stanler-skills                 sync: pull the pack, fetch changed skills, relink
  stanler-skills --update        the same, and ask again: groups, agents, reminder
  stanler-skills mode            pick a mode (prints it when not in a terminal)
  stanler-skills mode <name>     switch mode: all, project, hackathon, planning, video
  stanler-skills mode --show     print the current mode and its skills
  stanler-skills --list          groups, skills, what's installed and visible
  stanler-skills --uninstall     remove the pack; asks what
  stanler-skills --help          this text

Skill versions: scripts/bump.sh in a clone, then commit skills.lock
HELP
	exit 0
fi

REPO_URL="${STANLER_SKILLS_REPO:-https://github.com/xStanler/stanler-skills.git}"
STATE_DIR="${STANLER_SKILLS_HOME:-$HOME/.stanler-skills}"
STORE_DIR="$STATE_DIR/store"
CACHE_DIR="$STATE_DIR/cache"
SETTINGS_FILE="$STATE_DIR/settings.conf"
INSTALLED_FILE="$STATE_DIR/installed.conf"
STAMP="$(date +%Y-%m-%d-%H%M%S)"
STALL="-c http.lowSpeedLimit=1000 -c http.lowSpeedTime=60" # abort transfers stuck under 1 KB/s for 60 s
RULE_START="<!-- stanler-skills:start -->" RULE_END="<!-- stanler-skills:end -->"
# Agents: id, label, skills folder, global rules file ("" = none), folder that shows it's installed
A_ID=(claude codex cursor gemini)
A_LABEL=("Claude Code" "Codex CLI" "Cursor" "Gemini CLI")
A_SKILLS=("$HOME/.claude/skills" "$HOME/.agents/skills" "$HOME/.cursor/skills" "$HOME/.gemini/skills")
A_RULES=("$HOME/.claude/CLAUDE.md" "$HOME/.codex/AGENTS.md" "" "$HOME/.gemini/GEMINI.md")
A_HOME=("$HOME/.claude" "$HOME/.codex" "$HOME/.cursor" "$HOME/.gemini")

# ---------------------------------------------------------------- prompts
# Arrow-key menus in the style of `npx skills` / @clack/prompts, as in stanler-nvim-setup.
# Keys are read from /dev/tty, so they work with "curl | bash" too. Works with bash 3.2.
R=$'\033[0m' DIM=$'\033[90m' CYAN=$'\033[36m' GREEN=$'\033[32m' YELLOW=$'\033[33m' BOLD=$'\033[1m' INV=$'\033[30;46m'
CLR=$'\033[2K'
TTY="${STANLER_SKILLS_TTY:-/dev/tty}"
has_tty() {
	[[ -n "${TTY_OPEN:-}" ]] && return 0
	[[ -t 1 || -n "${STANLER_SKILLS_TTY:-}" ]] || return 1 # STANLER_SKILLS_TTY: keys from a file, for tests
	{ : <"$TTY"; } 2>/dev/null || return 1
	exec 3<"$TTY"; TTY_OPEN=1
}
cols() { local c; c="$(tput cols 2>/dev/null || echo 80)"; echo "${c:-80}"; }
cursor_on() { printf '\033[?25h'; }
trap cursor_on EXIT

intro() { printf '\n%s┌%s  %s %s %s\n' "$DIM" "$R" "$INV" "$1" "$R"; }
gap() { printf '%s│%s\n' "$DIM" "$R"; }
step() { gap; printf '%s●%s  %s\n' "$CYAN" "$R" "$*"; }
note() { printf '%s│  %s%s\n' "$DIM" "$*" "$R"; }
outro() { gap; printf '%s└%s  %s%s%s\n\n' "$DIM" "$R" "$GREEN" "$*" "$R"; }
close_prompt() {
	printf '\033[%dA\033[J' "$1"
	printf '%s◇%s  %s\n%s│  %s%s\n' "$GREEN" "$R" "$2" "$DIM" "$3" "$R"
}
read_key() {
	local k rest
	IFS= read -rsn1 -u 3 k || { KEY=esc; return; }
	case "$k" in
		$'\033')
			if IFS= read -rsn2 -t 1 -u 3 rest; then
				case "$rest" in
					"[A" | "OA") KEY=up ;; "[B" | "OB") KEY=down ;; "[C" | "OC") KEY=right ;; "[D" | "OD") KEY=left ;;
					*) KEY=other ;;
				esac
			else KEY=esc; fi ;;
		" ") KEY=space ;;
		"") KEY=enter ;;
		$'\t') KEY=tab ;;
		*) KEY="$k" ;;
	esac
}
# select_one "title" start option...: sets CHOICE to the chosen index, or -1 for Esc / q
select_one() {
	local title="$1" cur="$2"; shift 2
	local opts=("$@") n=$# rows=$(($# + 2)) i
	gap
	printf '\033[?25l'
	while :; do
		printf '%s%s◆%s  %s%s%s\n' "$CLR" "$CYAN" "$R" "$BOLD" "$title" "$R"
		for ((i = 0; i < n; i++)); do
			if ((i == cur)); then printf '%s%s│%s  %s●%s %s\n' "$CLR" "$CYAN" "$R" "$GREEN" "$R" "${opts[i]}"
			else printf '%s%s│%s  %s○ %s%s\n' "$CLR" "$CYAN" "$R" "$DIM" "${opts[i]}" "$R"; fi
		done
		printf '%s%s└%s\n' "$CLR" "$CYAN" "$R"
		read_key
		case "$KEY" in
			up | k) cur=$(((cur - 1 + n) % n)) ;;
			down | j | tab) cur=$(((cur + 1) % n)) ;;
			enter) CHOICE=$cur; break ;;
			esc | q | Q) CHOICE=-1; break ;;
		esac
		printf '\033[%dA' "$rows"
	done
	cursor_on
	close_prompt "$rows" "$title" "$( ((CHOICE >= 0)) && echo "${opts[CHOICE]}" || echo cancelled)"
}
# select_many "title": checklist over LABELS / HINTS; updates CHECKED (0/1). Returns 1 for Esc / q.
select_many() {
	local title="$1" n=${#LABELS[@]} cur=0 rows=$((${#LABELS[@]} + 3)) i all width hint picked=""
	width=$(cols)
	gap
	printf '\033[?25l'
	while :; do
		printf '%s%s◆%s  %s%s%s\n' "$CLR" "$CYAN" "$R" "$BOLD" "$title" "$R"
		printf '%s%s│%s  %sup/down move  space toggle  a all/none  enter confirm%s\n' "$CLR" "$CYAN" "$R" "$DIM" "$R"
		for ((i = 0; i < n; i++)); do
			hint="${HINTS[i]}"; hint="${hint:0:$((width - ${#LABELS[i]} - 10 > 0 ? width - ${#LABELS[i]} - 10 : 0))}"
			printf '%s%s│%s  ' "$CLR" "$CYAN" "$R"
			((i == cur)) && printf '%s❯%s ' "$CYAN" "$R" || printf '  '
			[[ ${CHECKED[i]} == 1 ]] && printf '%s◼%s ' "$GREEN" "$R" || printf '%s◻%s ' "$DIM" "$R"
			((i == cur)) && printf '%s%s%s' "$BOLD" "${LABELS[i]}" "$R" || printf '%s' "${LABELS[i]}"
			printf '  %s%s%s\n' "$DIM" "$hint" "$R"
		done
		printf '%s%s└%s\n' "$CLR" "$CYAN" "$R"
		read_key
		case "$KEY" in
			up | k) cur=$(((cur - 1 + n) % n)) ;;
			down | j | tab) cur=$(((cur + 1) % n)) ;;
			space) CHECKED[cur]=$((1 - CHECKED[cur])) ;;
			a | A)
				all=0
				for ((i = 0; i < n; i++)); do [[ ${CHECKED[i]} == 1 ]] || all=1; done
				for ((i = 0; i < n; i++)); do CHECKED[i]=$all; done ;;
			enter) break ;;
			esc | q | Q) cursor_on; close_prompt "$rows" "$title" cancelled; return 1 ;;
		esac
		printf '\033[%dA' "$rows"
	done
	cursor_on
	for ((i = 0; i < n; i++)); do [[ ${CHECKED[i]} == 1 ]] && picked+="${picked:+, }${LABELS[i]}"; done
	close_prompt "$rows" "$title" "${picked:-none}"
}

# Groups (G_*) that open into their skills (L_*). Updates SK_ON (0/1 per skill). Returns 1 for Esc / q.
# One group is open at a time, so the list fits the screen.
group_count() { # sets GC_ON / GC_ALL for group $1
	local i; GC_ON=0 GC_ALL=0
	for i in "${!L_NAME[@]}"; do
		has "${L_GROUPS[i]}" "${G_ID[$1]}" || continue
		GC_ALL=$((GC_ALL + 1)); [[ ${SK_ON[i]} == 1 ]] && GC_ON=$((GC_ON + 1))
	done
	return 0
}
build_rows() { # ROWS_G / ROWS_S: group index and skill index (-1 for the group's own row)
	local g i; ROWS_G=() ROWS_S=()
	for g in "${!G_ID[@]}"; do
		ROWS_G+=("$g"); ROWS_S+=(-1)
		((g == OPEN)) || continue
		for i in "${!L_NAME[@]}"; do has "${L_GROUPS[i]}" "${G_ID[g]}" && { ROWS_G+=("$g"); ROWS_S+=("$i"); }; done
	done
	return 0
}
cut_to() { local w=$(($2 > 0 ? $2 : 0)); echo "${1:0:$w}"; }
select_skills() {
	local title="$1" cur=0 height=0 lines r g s n i all width name hint picked=""
	OPEN=-1
	width=$(cols)
	gap
	printf '\033[?25l'
	while :; do
		build_rows
		n=${#ROWS_G[@]}
		printf '%s%s◆%s  %s%s%s\n' "$CLR" "$CYAN" "$R" "$BOLD" "$title" "$R"
		printf '%s%s│%s  %sup/down move  space toggle  tab open/close a group  a all/none  enter confirm%s\n' "$CLR" "$CYAN" "$R" "$DIM" "$R"
		for ((r = 0; r < n; r++)); do
			g=${ROWS_G[r]} s=${ROWS_S[r]}
			printf '%s%s│%s  ' "$CLR" "$CYAN" "$R"
			if ((s >= 0)); then
				name="${L_NAME[s]}"; hint="$(cut_to "$(hint_of "$name")" $((width - ${#name} - 16)))"
				printf '    '
				((r == cur)) && printf '%s❯%s ' "$CYAN" "$R" || printf '  '
				[[ ${SK_ON[s]} == 1 ]] && printf '%s◼%s ' "$GREEN" "$R" || printf '%s◻%s ' "$DIM" "$R"
				((r == cur)) && printf '%s%s%s' "$BOLD" "$name" "$R" || printf '%s' "$name"
			else
				group_count "$g"
				name="${G_LABEL[g]}"; hint="$(cut_to "$GC_ON/$GC_ALL: ${G_HINT[g]}" $((width - ${#name} - 14)))"
				((r == cur)) && printf '%s❯%s ' "$CYAN" "$R" || printf '  '
				if ((GC_ON == GC_ALL)); then printf '%s◼%s ' "$GREEN" "$R"
				elif ((GC_ON)); then printf '%s▣%s ' "$YELLOW" "$R"
				else printf '%s◻%s ' "$DIM" "$R"; fi
				((g == OPEN)) && printf '%sv %s' "$DIM" "$R" || printf '%s> %s' "$DIM" "$R"
				((r == cur)) && printf '%s%s%s' "$BOLD" "$name" "$R" || printf '%s' "$name"
			fi
			printf '  %s%s%s\n' "$DIM" "$hint" "$R"
		done
		printf '%s%s└%s\n' "$CLR" "$CYAN" "$R"
		# Pad to the tallest list drawn so far, so closing a group leaves no stale lines
		lines=$((n + 3))
		for ((i = lines; i < height; i++)); do printf '%s\n' "$CLR"; done
		((lines > height)) && height=$lines
		read_key
		g=${ROWS_G[cur]} s=${ROWS_S[cur]}
		case "$KEY" in
			up | k) cur=$(((cur - 1 + n) % n)) ;;
			down | j) cur=$(((cur + 1) % n)) ;;
			tab | right | left | l | h)
				case "$KEY" in
					right | l) OPEN=$g ;;
					left | h) OPEN=-1 ;;
					tab) if ((OPEN == g)); then OPEN=-1; else OPEN=$g; fi ;;
				esac
				build_rows # keep the cursor on the group's own row
				for ((r = 0; r < ${#ROWS_G[@]}; r++)); do ((ROWS_S[r] < 0 && ROWS_G[r] == g)) && cur=$r; done ;;
			space)
				if ((s >= 0)); then SK_ON[s]=$((1 - SK_ON[s]))
				else
					group_count "$g"; all=0; ((GC_ON < GC_ALL)) && all=1
					for i in "${!L_NAME[@]}"; do has "${L_GROUPS[i]}" "${G_ID[g]}" && SK_ON[i]=$all; done
				fi ;;
			a | A)
				all=0
				for i in "${!L_NAME[@]}"; do has "${L_GROUPS[i]}" core || [[ ${SK_ON[i]} == 1 ]] || all=1; done
				for i in "${!L_NAME[@]}"; do has "${L_GROUPS[i]}" core || SK_ON[i]=$all; done ;;
			enter) break ;;
			esc | q | Q) cursor_on; close_prompt "$height" "$title" cancelled; return 1 ;;
		esac
		printf '\033[%dA' "$height"
	done
	cursor_on
	for g in "${!G_ID[@]}"; do
		group_count "$g"
		if ((GC_ON == GC_ALL)); then picked+="${picked:+, }${G_LABEL[g]}"
		elif ((GC_ON)); then picked+="${picked:+, }${G_LABEL[g]} ($GC_ON/$GC_ALL)"; fi
	done
	close_prompt "$height" "$title" "${picked:-none}"
}

# ---------------------------------------------------------------- helpers
NOTES=()
add_note() { NOTES+=("$*"); }
has() { case ",$1," in *",$2,"*) return 0 ;; esac; return 1; } # has "a,b,c" b
trim() { local s="$1"; s="${s#"${s%%[![:space:]]*}"}"; echo "${s%"${s##*[![:space:]]}"}"; }
conf_get() { [[ -f "$1" ]] && tr -d '\r' <"$1" | sed -n "s/^[[:space:]]*$2[[:space:]]*=[[:space:]]*//p" | tail -n1 | sed 's/[[:space:]]*$//' || true; }

# Pack files
G_ID=() G_LABEL=() G_HINT=() M_ID=() M_LABEL=() M_GROUPS=() M_HINT=()
L_NAME=() L_GROUPS=() L_REPO=() L_COMMIT=() L_PATH=() L_INC=()
load_pack() {
	local line a b c d
	# Lines are stripped of \r: a Windows checkout may have CRLF endings
	while IFS= read -r line; do
		line="${line%$'\r'}"
		[[ "$line" =~ ^[[:space:]]*(#|$) ]] && continue
		IFS='|' read -r a b c <<<"$line"
		G_ID+=("$(trim "$a")"); G_LABEL+=("$(trim "$b")"); G_HINT+=("$(trim "$c")")
	done <"$PACK_DIR/groups.conf"
	while IFS= read -r line; do
		line="${line%$'\r'}"
		[[ "$line" =~ ^[[:space:]]*(#|$) ]] && continue
		IFS='|' read -r a b c d <<<"$line"
		M_ID+=("$(trim "$a")"); M_LABEL+=("$(trim "$b")"); M_GROUPS+=("$(trim "$c")"); M_HINT+=("$(trim "$d")")
	done <"$PACK_DIR/modes.conf"
	while IFS= read -r line; do
		line="${line%$'\r'}"
		read -r a b c d line <<<"$line"
		[[ -z "$a" || "$a" == \#* ]] && continue
		set -- $line
		L_NAME+=("$a"); L_GROUPS+=("$b"); L_REPO+=("$c"); L_COMMIT+=("$d"); L_PATH+=("${1:-}"); L_INC+=("${2:-}")
	done <"$PACK_DIR/skills.lock"
}
HN_NAME=() HN_HINT=()
hint_of() { # hint for skill $1 from hints.conf, loaded on first use
	local line a b i
	if ((${#HN_NAME[@]} == 0)) && [[ -f "$PACK_DIR/hints.conf" ]]; then
		while IFS= read -r line; do
			line="${line%$'\r'}"
			[[ "$line" =~ ^[[:space:]]*(#|$) ]] && continue
			IFS='|' read -r a b <<<"$line"
			HN_NAME+=("$(trim "$a")"); HN_HINT+=("$(trim "$b")")
		done <"$PACK_DIR/hints.conf"
	fi
	for i in "${!HN_NAME[@]}"; do [[ "${HN_NAME[i]}" == "$1" ]] && { echo "${HN_HINT[i]}"; return 0; }; done
	return 0
}

# Installed skills: "name = commit" in installed.conf, kept in two arrays
I_NAME=() I_COMMIT=()
load_installed() {
	local line n c
	[[ -f "$INSTALLED_FILE" ]] || return 0
	while IFS= read -r line; do
		[[ "$line" =~ ^[[:space:]]*([^#=[:space:]]+)[[:space:]]*=[[:space:]]*([^[:space:]]*) ]] || continue
		I_NAME+=("${BASH_REMATCH[1]}"); I_COMMIT+=("${BASH_REMATCH[2]}")
	done <"$INSTALLED_FILE"
}
inst_commit() { local i; for i in "${!I_NAME[@]}"; do [[ "${I_NAME[i]}" == "$1" ]] && { echo "${I_COMMIT[i]}"; return 0; }; done; return 1; }
inst_set() {
	local i
	for i in "${!I_NAME[@]}"; do [[ "${I_NAME[i]}" == "$1" ]] && { I_COMMIT[i]="$2"; return; }; done
	I_NAME+=("$1"); I_COMMIT+=("$2")
}
save_installed() {
	local i
	mkdir -p "$STATE_DIR"
	{
		echo "# Skills in the store and the commit they came from. Written by the installer."
		for i in "${!I_NAME[@]}"; do [[ -n "${I_NAME[i]}" ]] && echo "${I_NAME[i]} = ${I_COMMIT[i]}"; done
	} >"$INSTALLED_FILE"
}
save_settings() {
	mkdir -p "$STATE_DIR"
	local IFS=,
	{
		echo "# stanler-skills settings. Written by the installer; edit, then run stanler-skills."
		echo "groups = $SEL_GROUPS"
		echo "skills = $PICKED"
		echo "known = $KNOWN"
		echo "seen = ${G_ID[*]}"
		echo "agents = $SEL_AGENTS"
		echo "mode = $MODE"
		echo "hook = $HOOK"
		echo "vault = $([[ -n "$USE_VAULT" || -n "$SAVED_VAULT" ]] && echo "$VAULT_DIR")"
	} >"$SETTINGS_FILE"
}

# Is skill $1 (lock index) visible in mode $2? Core skills always are.
visible() {
	local g mg="" i
	has "${L_GROUPS[$1]}" core && return 0
	for i in "${!M_ID[@]}"; do [[ "${M_ID[i]}" == "$2" ]] && mg="${M_GROUPS[i]}"; done
	[[ -z "$mg" || "$mg" == "*" ]] && return 0
	local IFS=,
	for g in ${L_GROUPS[$1]}; do has "$mg" "$g" && return 0; done
	return 1
}

# Links (symlinks)
# A link is ours when it points into the store. Checked by spelling and by identity (-ef: same
# folder on disk), since one folder can have two spellings (macOS /var = /private/var, Git Bash /tmp).
is_ours() {
	[[ -L "$1" ]] || return 1
	local t; t="$(readlink "$1")"
	[[ "$t" == "$STORE_DIR/"* ]] || [[ "$1" -ef "$STORE_DIR/$(basename "$t")" ]]
}
set_link() { # link target agent
	local link="$1" target="$2" bak
	if [[ -L "$link" ]]; then
		is_ours "$link" && [[ "$(basename "$(readlink "$link")")" == "$(basename "$target")" ]] && return 0
		is_ours "$link" || add_note "Replaced link $link (was -> $(readlink "$link"))"
		rm -f "$link"
	elif [[ -e "$link" ]]; then
		bak="$STATE_DIR/backups/$STAMP/$3"
		mkdir -p "$bak"; mv "$link" "$bak/"
		add_note "Moved your existing $(basename "$link") to $bak"
	fi
	mkdir -p "$(dirname "$link")"
	ln -s "$target" "$link"
}

# The `stanler-skills` command: a link in ~/.local/bin to this script
install_launcher() {
	local bin="$HOME/.local/bin" target="$PACK_DIR/install.sh" rc
	if [[ "$(readlink "$bin/stanler-skills" 2>/dev/null)" != "$target" ]]; then
		mkdir -p "$bin"; chmod +x "$target"; ln -sf "$target" "$bin/stanler-skills"
	fi
	[[ -n "${STANLER_SKILLS_NO_PATH:-}" ]] && return 0
	case ":$PATH:" in
		*":$bin:"*) ;;
		*)
			case "${SHELL:-}" in */zsh) rc="$HOME/.zshrc" ;; *) rc="$HOME/.bashrc" ;; esac
			if ! grep -qs '\.local/bin' "$rc"; then
				echo 'export PATH="$HOME/.local/bin:$PATH"' >>"$rc"
				add_note "Added ~/.local/bin to PATH in $rc (open a new terminal to use stanler-skills)"
			fi ;;
	esac
}

# The rule block in an agent's global instructions file
set_rule_block() { # file on(1/0)
	local file="$1" tmp
	[[ "$2" == 1 || -f "$file" ]] || return 0
	mkdir -p "$(dirname "$file")"; touch "$file"
	tmp="$(mktemp)"
	awk -v s="$RULE_START" -v e="$RULE_END" '$0==s{skip=1;next} $0==e{skip=0;next} !skip' "$file" |
		awk 'NF{for(;b>0;b--)print "";print;next}{b++}' >"$tmp" # also drops trailing blank lines
	if [[ "$2" == 1 ]]; then
		[[ -s "$tmp" ]] && echo >>"$tmp"
		{ echo "$RULE_START"; cat "$PACK_DIR/rules/skills-rule.md"; echo "$RULE_END"; } >>"$tmp"
	fi
	cmp -s "$tmp" "$file" || cat "$tmp" >"$file"
	rm -f "$tmp"
}

# The reminder hook ships as a Claude Code plugin from this pack's own marketplace
set_claude_hook() { # on(1/0)
	if ! command -v claude >/dev/null 2>&1; then
		[[ "$1" == 1 ]] && add_note "claude CLI not found: skipped the skill reminder hook"
		return 0
	fi
	local markets out
	markets="$(claude plugin marketplace list 2>&1 || true)"
	if [[ "$1" == 1 ]]; then
		if [[ "$markets" != *stanler-skills* ]]; then
			out="$(claude plugin marketplace add "$PACK_DIR" 2>&1)" || { add_note "Couldn't add the stanler-skills marketplace: $out"; return 0; }
		else claude plugin marketplace update stanler-skills >/dev/null 2>&1 || true; fi
		out="$(claude plugin install stanler-skills@stanler-skills 2>&1)" || [[ "$out" == *already* ]] ||
			add_note "Couldn't install the reminder hook plugin: $out"
	elif [[ "$markets" == *stanler-skills* ]]; then
		claude plugin uninstall stanler-skills@stanler-skills >/dev/null 2>&1 || true
		claude plugin marketplace remove stanler-skills >/dev/null 2>&1 || true
	fi
}

# Memory group: install Obsidian, scaffold the vault, wire the SessionStart hook and rule blocks
native() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else echo "$1"; fi; } # Git Bash: node wants C:/ paths
install_obsidian() {
	if [[ "${STANLER_SKILLS_OBSIDIAN:-}" == off ]]; then note "Obsidian: skipped (STANLER_SKILLS_OBSIDIAN=off)"; return 0; fi
	command -v obsidian >/dev/null 2>&1 && { note "Obsidian: already installed"; return 0; }
	case "$(uname -s)" in
		Darwin)
			[[ -d /Applications/Obsidian.app || -d "$HOME/Applications/Obsidian.app" ]] && { note "Obsidian: already installed"; return 0; }
			if command -v brew >/dev/null 2>&1; then
				note "Installing Obsidian with brew"
				brew install --cask obsidian >/dev/null 2>&1 && note "Obsidian: installed" || add_note "Obsidian install failed: get it from https://obsidian.md/download"
			else add_note "Obsidian isn't installed and brew is missing: get it from https://obsidian.md/download"; fi ;;
		MINGW* | MSYS* | CYGWIN*)
			[[ -n "${LOCALAPPDATA:-}" && -f "$(cygpath -u "$LOCALAPPDATA")/Programs/Obsidian/Obsidian.exe" ]] && { note "Obsidian: already installed"; return 0; }
			if command -v winget >/dev/null 2>&1; then
				winget list --id Obsidian.Obsidian --exact --accept-source-agreements >/dev/null 2>&1 && { note "Obsidian: already installed"; return 0; }
				local wa=(install Obsidian.Obsidian --exact --silent --accept-package-agreements --accept-source-agreements)
				[[ -n "${STANLER_SKILLS_OBSIDIAN_DIR:-}" ]] && wa+=(--location "$STANLER_SKILLS_OBSIDIAN_DIR")
				note "Installing Obsidian with winget"
				winget "${wa[@]}" >/dev/null 2>&1 && note "Obsidian: installed" || add_note "Obsidian install failed: get it from https://obsidian.md/download"
			else add_note "Obsidian isn't installed and winget is missing: get it from https://obsidian.md/download"; fi ;;
		*)
			if command -v flatpak >/dev/null 2>&1; then
				flatpak info md.obsidian.Obsidian >/dev/null 2>&1 && { note "Obsidian: already installed"; return 0; }
				note "Installing Obsidian with flatpak"
				flatpak install -y --noninteractive flathub md.obsidian.Obsidian >/dev/null 2>&1 && note "Obsidian: installed" || add_note "Obsidian install failed: get it from https://obsidian.md/download"
			else add_note "Obsidian isn't installed: get it from https://obsidian.md/download (or install flatpak and run stanler-skills again)"; fi ;;
	esac
}
set_vault() { # on(1/0)
	if ! command -v node >/dev/null 2>&1; then add_note "node not found: skipped the memory vault setup (install Node.js, then run stanler-skills)"; return 0; fi
	local script keep="" drop="" a out settings sel="$SEL_AGENTS" claude_on=0
	[[ "$1" == 1 ]] || sel=""
	has "$sel" claude && claude_on=1
	script="$(native "$PACK_DIR/scripts/setup-vault.mjs")"; settings="$(native "$HOME/.claude/settings.json")"
	for a in "${!A_ID[@]}"; do
		[[ -n "${A_RULES[a]}" ]] || continue
		if has "$sel" "${A_ID[a]}"; then keep+="${keep:+,}$(native "${A_RULES[a]}")"; else drop+="${drop:+,}$(native "${A_RULES[a]}")"; fi
	done
	if [[ "$1" == 1 ]]; then
		local args=("$script" --vault "$(native "$VAULT_DIR")")
		[[ -n "$keep" ]] && args+=(--rules "$keep")
		((claude_on)) && args+=(--claude-settings "$settings")
		node "${args[@]}" 2>&1 | while IFS= read -r l; do note "$l"; done
	fi
	if [[ -n "$drop" || "$1" != 1 ]]; then
		local args=("$script" --remove --vault "$(native "$VAULT_DIR")" --rules "$drop")
		((claude_on)) || args+=(--claude-settings "$settings")
		out="$(node "${args[@]}" 2>&1)" || true
		[[ "$1" == 1 ]] || while IFS= read -r l; do note "$l"; done <<<"$out"
	fi
}

# ---------------------------------------------------------------- fetching
# One shallow, blob-less, sparse checkout per source repo at the pinned commit.
fetch_repo() { # repo commit lock-index...
	local repo="$1" commit="$2" dir i e full="" patterns=()
	shift 2
	dir="$CACHE_DIR/${repo//\//__}"
	# Each step checks its result: set -e is off inside the caller's `if`
	rm -rf "$dir"; mkdir -p "$dir" || return 1
	git -C "$dir" init -q || return 1
	git -C "$dir" remote add origin "https://github.com/$repo.git" || return 1
	for i in "$@"; do
		if [[ "${L_PATH[i]}" == . ]]; then
			local inc=() exc=()
			local IFS=,
			for e in ${L_INC[i]}; do [[ "$e" == !* ]] && exc+=("${e#!}") || inc+=("$e"); done
			unset IFS
			if ((${#inc[@]})); then for e in "${inc[@]}"; do patterns+=("/$e"); done
			elif ((${#exc[@]})); then patterns+=("/*"); for e in "${exc[@]}"; do patterns+=("!/$e/"); done
			else full=1; fi
		else patterns+=("/${L_PATH[i]}/"); fi
	done
	# Patterns go through stdin: Git Bash would rewrite /skills/x/ arguments into Windows paths
	if [[ -z "$full" ]]; then printf '%s\n' "${patterns[@]}" | git -C "$dir" sparse-checkout set --no-cone --stdin || return 1; fi
	# Checkout downloads the blobs too; both give up on a transfer that stalls for 60 s
	git -C "$dir" $STALL fetch -q --depth 1 --filter=blob:none origin "$commit" || return 1
	git -C "$dir" $STALL -c advice.detachedHead=false checkout -q --force FETCH_HEAD || return 1
	FETCHED="$dir"
}
copy_skill() { # lock-index source-checkout
	local i="$1" src="$2" dest="$STORE_DIR/${L_NAME[$1]}" e name
	rm -rf "$dest"; mkdir -p "$dest"
	if [[ "${L_PATH[i]}" == . ]]; then
		local inc="" exc=""
		local IFS=,
		for e in ${L_INC[i]}; do [[ "$e" == !* ]] && exc+=",${e#!}" || inc+=",$e"; done
		unset IFS
		for e in "$src"/* "$src"/.[!.]*; do
			[[ -e "$e" ]] || continue
			name="$(basename "$e")"
			if [[ -n "$inc" ]]; then has "${inc#,}" "$name" || continue
			else
				[[ -d "$e" && "$name" == .* ]] && continue
				[[ -n "$exc" ]] && has "${exc#,}" "$name" && continue
			fi
			cp -R "$e" "$dest/" || return 1
		done
	else
		cp -R "$src/${L_PATH[i]}/." "$dest/" || return 1
	fi
	# Never record a skill as installed without its SKILL.md
	[[ -f "$dest/SKILL.md" ]] || { echo "${L_NAME[i]}: no SKILL.md at ${L_REPO[i]}/${L_PATH[i]}" >&2; rm -rf "$dest"; return 1; }
}

# ================================================================ pack
command -v git >/dev/null 2>&1 || { echo "git is required: install it, then run this again"; exit 1; }
SELF="${BASH_SOURCE[0]:-}"
if [[ -n "$SELF" && -f "$SELF" ]]; then
	SELF="$(cd "$(dirname "$SELF")" && pwd -P)"
	[[ -f "$SELF/skills.lock" ]] || SELF=""
fi
if [[ -n "$SELF" ]]; then PACK_DIR="$SELF"; else PACK_DIR="$STATE_DIR/pack"; fi
if [[ "$PACK_DIR" != "$STATE_DIR/pack" ]]; then PACK_STATE="local clone $PACK_DIR"; MANAGED=""
elif [[ -d "$PACK_DIR/.git" ]]; then git -C "$PACK_DIR" pull -q --ff-only; PACK_STATE=pulled; MANAGED=1
else mkdir -p "$STATE_DIR"; git clone -q "$REPO_URL" "$PACK_DIR"; PACK_STATE=cloned; MANAGED=1
fi

load_pack
load_installed
MODE="$(conf_get "$SETTINGS_FILE" mode)"; MODE="${MODE:-all}"
SEL_GROUPS="$(conf_get "$SETTINGS_FILE" groups)"
SEL_AGENTS="$(conf_get "$SETTINGS_FILE" agents)"
PICKED="$(conf_get "$SETTINGS_FILE" skills)"
KNOWN="$(conf_get "$SETTINGS_FILE" known)"
HOOK="$(conf_get "$SETTINGS_FILE" hook)"; HOOK="${HOOK:-smart}"
SAVED_VAULT="$(conf_get "$SETTINGS_FILE" vault)"
VAULT_DIR="${STANLER_SKILLS_VAULT:-${SAVED_VAULT:-$HOME/Vault}}"; VAULT_DIR="${VAULT_DIR/#\~/$HOME}"
USE_VAULT=""

# Link visible skills into each selected agent's folder; unlink everything else of ours
sync_links() {
	local a i dir e want
	for a in "${!A_ID[@]}"; do
		dir="${A_SKILLS[a]}"; want=","
		if has "$SEL_AGENTS" "${A_ID[a]}"; then
			for i in "${!L_NAME[@]}"; do
				inst_commit "${L_NAME[i]}" >/dev/null && visible "$i" "$MODE" && want+="${L_NAME[i]},"
			done
		fi
		if [[ -d "$dir" ]]; then
			for e in "$dir"/*; do
				is_ours "$e" && ! has "$want" "$(basename "$e")" && rm -f "$e"
			done
		fi
		local IFS=,
		for e in ${want#,}; do [[ -n "$e" ]] && set_link "$dir/$e" "$STORE_DIR/$e" "${A_ID[a]}"; done
		unset IFS
	done
}
show_mode() {
	local i m="" vis=() hid=()
	for i in "${!M_ID[@]}"; do [[ "${M_ID[i]}" == "$MODE" ]] && m=" (${M_HINT[i]})"; done
	echo "Mode: $MODE$m"
	for i in "${!L_NAME[@]}"; do
		inst_commit "${L_NAME[i]}" >/dev/null || continue
		if visible "$i" "$MODE"; then vis+=("${L_NAME[i]}"); else hid+=("${L_NAME[i]}"); fi
	done
	local IFS=,
	echo "Visible (${#vis[@]}): ${vis[*]:-}" | sed 's/,/, /g'
	((${#hid[@]})) && echo "Hidden in this mode (${#hid[@]}): ${hid[*]}" | sed 's/,/, /g'
	echo "Modes: ${M_ID[*]}   switch: stanler-skills mode <name>" | sed 's/,/, /g'
}

# ---------------------------------------------------------------- mode
if [[ "$CMD" == mode ]]; then
	[[ -f "$SETTINGS_FILE" ]] || { echo "stanler-skills isn't installed yet: run it without arguments first"; exit 1; }
	if [[ -z "$MODE_ARG" && -z "$SHOW_ONLY" ]] && has_tty; then
		intro "stanler-skills: mode"
		opts=() start=0
		for i in "${!M_ID[@]}"; do
			opts+=("$(printf '%-10s %s' "${M_LABEL[i]}" "${M_HINT[i]}")")
			[[ "${M_ID[i]}" == "$MODE" ]] && start=$i
		done
		select_one "Which skills should agents see?" "$start" "${opts[@]}"
		((CHOICE < 0)) && { outro "Mode unchanged: $MODE"; exit 0; }
		MODE_ARG="${M_ID[CHOICE]}"
	fi
	[[ -z "$MODE_ARG" ]] && { show_mode; exit 0; }
	ok=""; for i in "${!M_ID[@]}"; do [[ "${M_ID[i]}" == "$MODE_ARG" ]] && ok=1; done
	[[ -n "$ok" ]] || { echo "Unknown mode: $MODE_ARG. Modes: ${M_ID[*]}"; exit 1; }
	MODE="$MODE_ARG"
	sync_links
	save_settings
	show_mode
	echo "New agent sessions use this mode."
	for n in ${NOTES[@]+"${NOTES[@]}"}; do echo "  $n"; done
	exit 0
fi

# ---------------------------------------------------------------- list
if [[ "$CMD" == list ]]; then
	for g in "${!G_ID[@]}"; do
		printf '\n%s%s%s  %s%s%s\n' "$CYAN" "${G_LABEL[g]}" "$R" "$DIM" "${G_HINT[g]}" "$R"
		for i in "${!L_NAME[@]}"; do
			has "${L_GROUPS[i]}" "${G_ID[g]}" || continue
			if ! inst_commit "${L_NAME[i]}" >/dev/null; then s="  not installed"
			elif visible "$i" "$MODE"; then s="+ visible"; else s="- hidden"; fi
			printf '  %-16s %-32s %s\n' "$s" "${L_NAME[i]}" "${L_REPO[i]}"
		done
	done
	core=""; for i in "${!L_NAME[@]}"; do has "${L_GROUPS[i]}" core && core+="${core:+, }${L_NAME[i]}"; done
	printf '\nMode: %s. Always visible: %s\n' "$MODE" "$core"
	exit 0
fi

# ---------------------------------------------------------------- uninstall
if [[ "$CMD" == uninstall ]]; then
	intro "stanler-skills: uninstall"
	KEYS=(links rules hook command data vault)
	LABELS=("Skill links" "Skills rule" "Reminder hook" "stanler-skills command" "Downloaded skills and settings" "Memory vault wiring")
	HINTS=("in every agent's skills folder" "the stanler-skills block in CLAUDE.md / AGENTS.md / GEMINI.md"
		"Claude Code plugin stanler-skills" "~/.local/bin/stanler-skills" "$STATE_DIR (backups kept)"
		"SessionStart hook + vault block in rules files (the vault and Obsidian stay)")
	CHECKED=(1 1 1 1 1 1)
	if has_tty; then select_many "Remove what?" || { outro "Nothing removed"; exit 0; }; fi
	[[ ${CHECKED[5]} == 1 ]] && { set_vault 0; step "Memory vault wiring removed"; }
	if [[ ${CHECKED[0]} == 1 ]]; then
		for dir in "${A_SKILLS[@]}"; do for e in "$dir"/*; do is_ours "$e" && rm -f "$e"; done; done
		step "Skill links removed"
	fi
	if [[ ${CHECKED[1]} == 1 ]]; then
		for f in "${A_RULES[@]}"; do [[ -n "$f" && -f "$f" ]] && set_rule_block "$f" 0; done
		step "Rule blocks removed"
	fi
	[[ ${CHECKED[2]} == 1 ]] && { set_claude_hook 0; step "Reminder hook removed"; }
	[[ ${CHECKED[3]} == 1 ]] && { rm -f "$HOME/.local/bin/stanler-skills"; step "Command removed"; }
	if [[ ${CHECKED[4]} == 1 ]]; then
		if [[ ${CHECKED[0]} != 1 ]]; then note "Kept the data: skill links still point into it"
		else
			rm -rf "$STORE_DIR" "$CACHE_DIR" "$SETTINGS_FILE" "$INSTALLED_FILE"
			[[ -n "$MANAGED" ]] && note "The pack clone stays at $PACK_DIR; delete it by hand"
			step "Downloaded skills and settings removed"
		fi
	fi
	for n in ${NOTES[@]+"${NOTES[@]}"}; do note "$n"; done
	outro "Uninstalled"
	exit 0
fi

# ---------------------------------------------------------------- install / sync / update
intro "stanler-skills"
note "Pack: $PACK_STATE"
FIRST=""; [[ -f "$SETTINGS_FILE" ]] || FIRST=1
ASK=""; [[ -n "$FIRST" || "$CMD" == update ]] && has_tty && ASK=1

# Skills. Saved as the exact skills you ticked ("skills") and every skill you were shown ("known").
# A skill added to the pack later is on when you use one of its groups ("groups"), off otherwise.
SEEN="$(conf_get "$SETTINGS_FILE" seen)"
ENV_GROUPS="${STANLER_SKILLS_GROUPS:-}" ENV_SKIP="${STANLER_SKILLS_SKIP:-}"
SK_ON=()
for i in "${!L_NAME[@]}"; do
	if has "${L_GROUPS[i]}" core; then SK_ON[i]=1; continue; fi
	on=0
	IFS=, read -ra gs <<<"${L_GROUPS[i]}"
	if [[ -n "$ENV_GROUPS" ]]; then
		for g in "${gs[@]}"; do { has "$ENV_GROUPS" all || has "$ENV_GROUPS" "$g"; } && on=1; done
		has "$ENV_SKIP" "${L_NAME[i]}" && on=0
	elif [[ -n "$FIRST" ]]; then on=1
	elif has "$KNOWN" "${L_NAME[i]}"; then has "$PICKED" "${L_NAME[i]}" && on=1
	else
		for g in "${gs[@]}"; do { has "$SEL_GROUPS" "$g" || ! has "$SEEN" "$g"; } && on=1; done
	fi
	SK_ON[i]=$on
done
if [[ -n "$ASK" && -z "$ENV_GROUPS" ]]; then
	select_skills "Which skills do you want?" || { outro "Cancelled, nothing changed"; exit 0; }
fi
# A group is in use when it has a ticked skill of its own (shared ones like prototype don't count)
SEL_GROUPS="" PICKED="" KNOWN=""
for g in "${!G_ID[@]}"; do
	for i in "${!L_NAME[@]}"; do
		[[ "${L_GROUPS[i]}" == "${G_ID[g]}" && ${SK_ON[i]} == 1 ]] && { SEL_GROUPS+="${SEL_GROUPS:+,}${G_ID[g]}"; break; }
	done
done
for i in "${!L_NAME[@]}"; do
	has "${L_GROUPS[i]}" core && continue
	KNOWN+="${KNOWN:+,}${L_NAME[i]}"
	[[ ${SK_ON[i]} == 1 ]] && PICKED+="${PICKED:+,}${L_NAME[i]}"
done

# Agents
LABELS=() HINTS=() CHECKED=()
for a in "${!A_ID[@]}"; do
	LABELS+=("${A_LABEL[a]}"); HINTS+=("${A_SKILLS[a]/#$HOME/~}")
	if [[ -n "$FIRST" ]]; then
		if [[ "${A_ID[a]}" == claude || -d "${A_HOME[a]}" ]]; then CHECKED+=(1); else CHECKED+=(0); fi
	elif has "$SEL_AGENTS" "${A_ID[a]}"; then CHECKED+=(1); else CHECKED+=(0); fi
done
if [[ -n "${STANLER_SKILLS_AGENTS:-}" ]]; then
	for a in "${!A_ID[@]}"; do
		if has "$STANLER_SKILLS_AGENTS" all || has "$STANLER_SKILLS_AGENTS" "${A_ID[a]}"; then CHECKED[a]=1; else CHECKED[a]=0; fi
	done
elif [[ -n "$ASK" ]]; then
	select_many "Which agents should get the skills?" || { outro "Cancelled, nothing changed"; exit 0; }
fi
SEL_AGENTS=""; for a in "${!A_ID[@]}"; do [[ ${CHECKED[a]} == 1 ]] && SEL_AGENTS+="${SEL_AGENTS:+,}${A_ID[a]}"; done

# Reminder hook (Claude Code)
[[ -n "${STANLER_SKILLS_HOOK:-}" ]] && HOOK="$STANLER_SKILLS_HOOK"
if [[ -n "$ASK" && -z "${STANLER_SKILLS_HOOK:-}" ]] && has "$SEL_AGENTS" claude; then
	hooks=(smart always off) start=0
	for i in 0 1 2; do [[ "${hooks[i]}" == "$HOOK" ]] && start=$i; done
	select_one "Remind Claude to check its skills on each prompt?" "$start" \
		"Smart     skip short replies like 'yes' or 'continue' (~25 tokens a prompt)" \
		"Always    every prompt" \
		"Off       rely on the CLAUDE.md rule only"
	((CHOICE < 0)) && { outro "Cancelled, nothing changed"; exit 0; }
	HOOK="${hooks[CHOICE]}"
fi

# Skills: core + every ticked skill
WANTED=()
for i in "${!L_NAME[@]}"; do [[ ${SK_ON[i]} == 1 ]] && WANTED+=("$i"); done
step "Fetching ${#WANTED[@]} skills"
mkdir -p "$STORE_DIR" "$CACHE_DIR"
FAILED=()
done_pairs=","
for i in "${WANTED[@]}"; do
	if [[ "${L_REPO[i]}" == local ]]; then copy_skill "$i" "$PACK_DIR"; inst_set "${L_NAME[i]}" local; continue; fi
	pair="${L_REPO[i]}@${L_COMMIT[i]}"
	has "$done_pairs" "$pair" && continue
	done_pairs+="$pair,"
	todo=() names=""
	for j in "${WANTED[@]}"; do
		[[ "${L_REPO[j]}@${L_COMMIT[j]}" == "$pair" ]] || continue
		if [[ "$(inst_commit "${L_NAME[j]}" || true)" != "${L_COMMIT[j]}" || ! -d "$STORE_DIR/${L_NAME[j]}" ]]; then
			todo+=("$j"); names+="${names:+, }${L_NAME[j]}"
		fi
	done
	((${#todo[@]})) || continue
	note "${L_REPO[i]}  $names"
	if (set -e; fetch_repo "${L_REPO[i]}" "${L_COMMIT[i]}" "${todo[@]}") >"$STATE_DIR/fetch.log" 2>&1 ||
		{ note "  retrying ${L_REPO[i]}"; (set -e; fetch_repo "${L_REPO[i]}" "${L_COMMIT[i]}" "${todo[@]}") >"$STATE_DIR/fetch.log" 2>&1; }; then
		dir="$CACHE_DIR/${L_REPO[i]//\//__}"
		for j in "${todo[@]}"; do
			if copy_skill "$j" "$dir"; then inst_set "${L_NAME[j]}" "${L_COMMIT[j]}"; else FAILED+=("${L_NAME[j]}"); fi
		done
		rm -rf "$dir" # a pinned commit is cheap to fetch again
	else
		for j in "${todo[@]}"; do FAILED+=("${L_NAME[j]}"); done
		add_note "Failed to fetch ${L_REPO[i]} at ${L_COMMIT[i]:0:12} ($names): $(tail -n1 "$STATE_DIR/fetch.log")"
	fi
done
# Drop skills no longer wanted (or no longer in the pack)
want_names=","; for i in "${WANTED[@]}"; do want_names+="${L_NAME[i]},"; done
DROPPED=()
for k in "${!I_NAME[@]}"; do
	has "$want_names" "${I_NAME[k]}" || { DROPPED+=("${I_NAME[k]}"); I_NAME[k]=""; }
done
save_installed
ok=""; for i in "${!M_ID[@]}"; do [[ "${M_ID[i]}" == "$MODE" ]] && ok=1; done; [[ -n "$ok" ]] || MODE=all

step "Linking skills for mode '$MODE'"
sync_links # unlinks dropped skills first, so deleting them below can't follow a link
for n in ${DROPPED[@]+"${DROPPED[@]}"}; do rm -rf "${STORE_DIR:?}/$n"; done
((${#DROPPED[@]})) && note "Removed: ${DROPPED[*]}"
rules=""
for a in "${!A_ID[@]}"; do
	on=0; has "$SEL_AGENTS" "${A_ID[a]}" && on=1
	((on)) && note "${A_LABEL[a]}: ${A_SKILLS[a]}"
	if [[ -n "${A_RULES[a]}" ]]; then
		set_rule_block "${A_RULES[a]}" "$on"
		((on)) && rules+="${rules:+, }${A_RULES[a]/#$HOME/~}"
	elif ((on)); then
		add_note "${A_LABEL[a]} has no global rules file: paste rules/skills-rule.md into Cursor Settings > Rules > User Rules"
	fi
done
step "Skill rule added to: ${rules:-none}"

if has "$SEL_AGENTS" claude; then
	step "Reminder hook: $HOOK"
	if [[ "$HOOK" == off ]]; then set_claude_hook 0; else set_claude_hook 1; fi
else set_claude_hook 0; fi

USE_VAULT=""
for i in "${!L_NAME[@]}"; do has "${L_GROUPS[i]}" memory && has "$PICKED" "${L_NAME[i]}" && USE_VAULT=1; done
if [[ -n "$USE_VAULT" ]]; then
	if [[ -n "$ASK" && -z "${STANLER_SKILLS_VAULT:-}" && -z "$SAVED_VAULT" ]]; then
		read -r -p "│  Memory vault folder [$VAULT_DIR]: " reply </dev/tty || reply=""
		[[ -n "${reply// /}" ]] && VAULT_DIR="$(trim "${reply/#\~/$HOME}")"
	fi
	step "Memory vault: $VAULT_DIR"
	install_obsidian
	set_vault 1
elif [[ -n "$SAVED_VAULT" ]]; then set_vault 0; fi

install_launcher
save_settings

gap
for n in ${NOTES[@]+"${NOTES[@]}"}; do note "$n"; done
total=0 vis=0
for i in "${!L_NAME[@]}"; do
	inst_commit "${L_NAME[i]}" >/dev/null || continue
	total=$((total + 1)); visible "$i" "$MODE" && vis=$((vis + 1))
done
if ((${#FAILED[@]})); then outro "Done with errors: ${#FAILED[@]} skills failed (${FAILED[*]}). Mode '$MODE': $vis skills visible."
else outro "Done. Mode '$MODE': $vis of $total skills visible. Switch with: stanler-skills mode"; fi
