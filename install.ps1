# stanler-skills for Windows: a grouped agent skill pack with modes.
# Fresh machine (PowerShell):
#   irm https://raw.githubusercontent.com/xStanler/stanler-skills/master/install.ps1 | iex
# Or, from a clone:
#   .\install.ps1
#
# Skills are fetched from their original repos at the commits pinned in skills.lock,
# kept in ~\.stanler-skills\store, and linked into each agent's skills folder.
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
#   $env:STANLER_SKILLS_GROUPS = "all" or "planning,video,..."   $env:STANLER_SKILLS_SKIP = "hackathon,caveman"
#   $env:STANLER_SKILLS_AGENTS = "all" or "claude,codex,cursor,gemini"
#   $env:STANLER_SKILLS_HOOK   = "smart", "always" or "off"
#   $env:STANLER_SKILLS_VAULT  = folder of the memory vault (default ~\Vault)   $env:STANLER_SKILLS_OBSIDIAN = "off" to skip installing Obsidian
#   $env:STANLER_SKILLS_OBSIDIAN_DIR = install folder for Obsidian (winget --location)
param([Parameter(ValueFromRemainingArguments = $true)][string[]]$Rest)

$ErrorActionPreference = "Stop"
$Cmd = "sync"; $ModeArg = $null; $ShowOnly = $false
for ($i = 0; $i -lt $Rest.Count; $i++) {
	$a = $Rest[$i]
	switch -Regex ($a) {
		'^--?(u|update)$' { $Cmd = "update" }
		'^--?uninstall$' { $Cmd = "uninstall" }
		'^--?(l|list)$' { $Cmd = "list" }
		'^(--?(h|help)|/\?)$' { $Cmd = "help" }
		'^--?show$' { $ShowOnly = $true }
		'^-?-?mode$' { $Cmd = "mode"; if ($i + 1 -lt $Rest.Count -and $Rest[$i + 1] -notmatch '^-') { $ModeArg = $Rest[++$i] } }
		default { throw "Unknown option: $a (try --help)" }
	}
}
if ($env:STANLER_SKILLS_UPDATE) { if ($Cmd -eq "sync") { $Cmd = "update" } }

if ($Cmd -eq "help") {
	@"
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
"@
	return
}

$RepoUrl = if ($env:STANLER_SKILLS_REPO) { $env:STANLER_SKILLS_REPO } else { "https://github.com/xStanler/stanler-skills.git" }
$StateDir = if ($env:STANLER_SKILLS_HOME) { $env:STANLER_SKILLS_HOME } else { Join-Path $env:USERPROFILE ".stanler-skills" }
$StoreDir = Join-Path $StateDir "store"
$CacheDir = Join-Path $StateDir "cache"
$SettingsFile = Join-Path $StateDir "settings.conf"
$InstalledFile = Join-Path $StateDir "installed.conf"
$Stamp = Get-Date -Format "yyyy-MM-dd-HHmmss"
$Stall = @("-c", "http.lowSpeedLimit=1000", "-c", "http.lowSpeedTime=60") # abort transfers stuck under 1 KB/s for 60 s
$Agents = @(
	[pscustomobject]@{ Id = "claude"; Label = "Claude Code"; Skills = "~\.claude\skills"; Rules = "~\.claude\CLAUDE.md"; Home = "~\.claude" }
	[pscustomobject]@{ Id = "codex"; Label = "Codex CLI"; Skills = "~\.agents\skills"; Rules = "~\.codex\AGENTS.md"; Home = "~\.codex" }
	[pscustomobject]@{ Id = "cursor"; Label = "Cursor"; Skills = "~\.cursor\skills"; Rules = $null; Home = "~\.cursor" }
	[pscustomobject]@{ Id = "gemini"; Label = "Gemini CLI"; Skills = "~\.gemini\skills"; Rules = "~\.gemini\GEMINI.md"; Home = "~\.gemini" }
)
function Resolve-Home($p) { if ($p) { $p -replace '^~', $env:USERPROFILE } }
$RuleStart = "<!-- stanler-skills:start -->"; $RuleEnd = "<!-- stanler-skills:end -->"

# ---------------------------------------------------------------- prompts
# Arrow-key menus in the style of `npx skills` / @clack/prompts, as in stanler-nvim-setup.
# Glyphs are built from code points so the file stays ASCII.
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
$G = @{
	Bar = [string][char]0x2502; Top = [string][char]0x250C; End = [string][char]0x2514
	Active = [string][char]0x25C6; Done = [string][char]0x25C7; Step = [string][char]0x25CF
	On = [string][char]0x25FC; Off = [string][char]0x25FB; Radio = [string][char]0x25CB; Ptr = [string][char]0x276F
}
function Test-Interactive {
	try { $Host.Name -eq "ConsoleHost" -and -not [Console]::IsInputRedirected -and -not [Console]::IsOutputRedirected -and [Console]::WindowWidth -gt 0 }
	catch { $false }
}
function Write-Row {
	$width = [Math]::Max(20, [Console]::WindowWidth - 1)
	$used = 0
	for ($i = 0; $i -lt $args.Count; $i += 2) {
		$text = [string]$args[$i]
		$color = if ($args[$i + 1]) { $args[$i + 1] } else { "Gray" }
		if ($used + $text.Length -gt $width) { $text = $text.Substring(0, [Math]::Max(0, $width - $used)) }
		if ($text) { Write-Host $text -ForegroundColor $color -NoNewline }
		$used += $text.Length
	}
	Write-Host (" " * ($width - $used))
}
function Write-Intro($title) { Write-Host ""; Write-Host "$($G.Top)  " -ForegroundColor DarkGray -NoNewline; Write-Host " $title " -ForegroundColor Black -BackgroundColor Cyan }
function Write-Gap { Write-Host $G.Bar -ForegroundColor DarkGray }
function Step($msg) { Write-Gap; Write-Host "$($G.Step)  " -ForegroundColor Cyan -NoNewline; Write-Host $msg }
function Write-Note($msg) { Write-Host "$($G.Bar)  " -ForegroundColor DarkGray -NoNewline; Write-Host $msg -ForegroundColor DarkGray }
function Write-Outro($msg) { Write-Gap; Write-Host "$($G.End)  " -ForegroundColor DarkGray -NoNewline; Write-Host $msg -ForegroundColor Green; Write-Host "" }
function Close-Prompt($top, $rows, $title, $answer) {
	[Console]::SetCursorPosition(0, $top)
	for ($i = 0; $i -lt $rows; $i++) { Write-Row "" }
	[Console]::SetCursorPosition(0, $top)
	Write-Host "$($G.Done)  " -ForegroundColor Green -NoNewline; Write-Host $title
	Write-Host "$($G.Bar)  " -ForegroundColor DarkGray -NoNewline; Write-Host $answer -ForegroundColor DarkGray
}
# Pick one: returns the index of the chosen option, or -1 for Esc / q
function Select-One($title, [string[]]$options, $start = 0) {
	Write-Gap
	$cur = $start; $rows = $options.Count + 2
	$draw = {
		Write-Row "$($G.Active)  " Cyan $title White
		for ($i = 0; $i -lt $options.Count; $i++) {
			if ($i -eq $cur) { Write-Row "$($G.Bar)  " Cyan "$($G.Step) " Green $options[$i] White }
			else { Write-Row "$($G.Bar)  " Cyan "$($G.Radio) " DarkGray $options[$i] DarkGray }
		}
		Write-Row $G.End Cyan
	}
	& $draw
	$top = [Console]::CursorTop - $rows
	$choice = $null
	[Console]::CursorVisible = $false
	try {
		while ($null -eq $choice) {
			switch ([Console]::ReadKey($true).Key.ToString()) {
				{ $_ -in "UpArrow", "K" } { $cur = ($cur - 1 + $options.Count) % $options.Count }
				{ $_ -in "DownArrow", "J", "Tab" } { $cur = ($cur + 1) % $options.Count }
				"Enter" { $choice = $cur }
				{ $_ -in "Escape", "Q" } { $choice = -1 }
			}
			[Console]::SetCursorPosition(0, $top); & $draw
		}
	} finally { [Console]::CursorVisible = $true }
	Close-Prompt $top $rows $title $(if ($choice -ge 0) { $options[$choice] } else { "cancelled" })
	$choice
}
# Check several: $items have Label, Hint and Checked; Checked is updated in place. $false for Esc / q.
function Select-Many($title, $items) {
	Write-Gap
	$cur = 0; $rows = $items.Count + 3
	$draw = {
		Write-Row "$($G.Active)  " Cyan $title White
		Write-Row "$($G.Bar)  " Cyan "up/down move  space toggle  a all/none  enter confirm" DarkGray
		for ($i = 0; $i -lt $items.Count; $i++) {
			$it = $items[$i]; $here = $i -eq $cur
			Write-Row "$($G.Bar)  " Cyan `
				$(if ($here) { "$($G.Ptr) " } else { "  " }) Cyan `
				$(if ($it.Checked) { "$($G.On) " } else { "$($G.Off) " }) $(if ($it.Checked) { "Green" } else { "DarkGray" }) `
				$it.Label $(if ($here) { "White" } else { "Gray" }) `
				$(if ($it.Hint) { "  $($it.Hint)" } else { "" }) DarkGray
		}
		Write-Row $G.End Cyan
	}
	& $draw
	$top = [Console]::CursorTop - $rows
	$done = $null
	[Console]::CursorVisible = $false
	try {
		while ($null -eq $done) {
			switch ([Console]::ReadKey($true).Key.ToString()) {
				{ $_ -in "UpArrow", "K" } { $cur = ($cur - 1 + $items.Count) % $items.Count }
				{ $_ -in "DownArrow", "J", "Tab" } { $cur = ($cur + 1) % $items.Count }
				"Spacebar" { $items[$cur].Checked = -not $items[$cur].Checked }
				"A" { $all = @($items | Where-Object { -not $_.Checked }).Count -gt 0; foreach ($it in $items) { $it.Checked = $all } }
				"Enter" { $done = $true }
				{ $_ -in "Escape", "Q" } { $done = $false }
			}
			[Console]::SetCursorPosition(0, $top); & $draw
		}
	} finally { [Console]::CursorVisible = $true }
	$picked = @($items | Where-Object Checked | ForEach-Object Label) -join ", "
	Close-Prompt $top $rows $title $(if (-not $done) { "cancelled" } elseif ($picked) { $picked } else { "none" })
	$done
}

# Groups that expand into their skills. $groups have Id, Label, Hint and Skills (names);
# $on maps skill name -> checked and is updated in place; $hints maps skill name -> hint.
# One group is open at a time, so the list fits the screen. $false for Esc / q.
function Select-Skills($title, $groups, $on, $hints) {
	Write-Gap
	$cur = 0; $open = $null; $height = 0
	$part = [string][char]0x25A3
	$rowsOf = {
		foreach ($g in $groups) {
			[pscustomobject]@{ Group = $g; Skill = $null }
			if ($open -eq $g.Id) { foreach ($n in $g.Skills) { [pscustomobject]@{ Group = $g; Skill = $n } } }
		}
	}
	$countOn = { param($g) @($g.Skills | Where-Object { $on[$_] }).Count }
	$draw = {
		$rows = @(& $rowsOf)
		Write-Row "$($G.Active)  " Cyan $title White
		Write-Row "$($G.Bar)  " Cyan "up/down move  space toggle  tab open/close a group  a all/none  enter confirm" DarkGray
		for ($i = 0; $i -lt $rows.Count; $i++) {
			$r = $rows[$i]; $here = $i -eq $cur
			$ptr = if ($here) { "$($G.Ptr) " } else { "  " }
			if ($r.Skill) {
				$c = $on[$r.Skill]
				Write-Row "$($G.Bar)  " Cyan "    $ptr" Cyan `
					$(if ($c) { "$($G.On) " } else { "$($G.Off) " }) $(if ($c) { "Green" } else { "DarkGray" }) `
					$r.Skill $(if ($here) { "White" } else { "Gray" }) "  $($hints[$r.Skill])" DarkGray
			} else {
				$g = $r.Group; $n = & $countOn $g
				$mark, $color = if ($n -eq $g.Skills.Count) { $G.On, "Green" } elseif ($n) { $part, "Yellow" } else { $G.Off, "DarkGray" }
				$arrow = if ($open -eq $g.Id) { "v " } else { "> " }
				Write-Row "$($G.Bar)  " Cyan $ptr Cyan "$mark " $color "$arrow" DarkGray `
					$g.Label $(if ($here) { "White" } else { "Gray" }) "  $n/$($g.Skills.Count): $($g.Hint)" DarkGray
			}
		}
		Write-Row $G.End Cyan
		# Pad to the tallest list drawn so far, so closing a group leaves no stale lines
		$lines = $rows.Count + 3
		for ($i = $lines; $i -lt $Script:PickHeight; $i++) { Write-Row "" }
		$Script:PickHeight = [Math]::Max($Script:PickHeight, $lines)
		$rows
	}
	$Script:PickHeight = 0
	$rows = & $draw
	$top = [Console]::CursorTop - $Script:PickHeight
	$done = $null
	[Console]::CursorVisible = $false
	try {
		while ($null -eq $done) {
			$r = $rows[$cur]
			switch ([Console]::ReadKey($true).Key.ToString()) {
				{ $_ -in "UpArrow", "K" } { $cur = ($cur - 1 + $rows.Count) % $rows.Count }
				{ $_ -in "DownArrow", "J" } { $cur = ($cur + 1) % $rows.Count }
				{ $_ -in "Tab", "RightArrow", "LeftArrow", "L", "H" } {
					$key = $_
					$wasOpen = $open -eq $r.Group.Id
					$open = if (($key -in "RightArrow", "L") -or ($key -eq "Tab" -and -not $wasOpen)) { $r.Group.Id } else { $null }
					# keep the cursor on the group's own row
					$rows = @(& $rowsOf)
					for ($i = 0; $i -lt $rows.Count; $i++) { if (-not $rows[$i].Skill -and $rows[$i].Group.Id -eq $r.Group.Id) { $cur = $i } }
				}
				"Spacebar" {
					if ($r.Skill) { $on[$r.Skill] = -not $on[$r.Skill] }
					else {
						$all = (& $countOn $r.Group) -lt $r.Group.Skills.Count
						foreach ($n in $r.Group.Skills) { $on[$n] = $all }
					}
				}
				"A" {
					$all = @($on.Keys | Where-Object { -not $on[$_] }).Count -gt 0
					foreach ($k in @($on.Keys)) { $on[$k] = $all }
				}
				"Enter" { $done = $true }
				{ $_ -in "Escape", "Q" } { $done = $false }
			}
			[Console]::SetCursorPosition(0, $top)
			$rows = & $draw
			$top = [Console]::CursorTop - $Script:PickHeight # the console may have scrolled
			if ($cur -ge $rows.Count) { $cur = $rows.Count - 1 }
		}
	} finally { [Console]::CursorVisible = $true }
	$picked = @(foreach ($g in $groups) {
		$n = & $countOn $g
		if ($n -eq $g.Skills.Count) { $g.Label } elseif ($n) { "$($g.Label) ($n/$($g.Skills.Count))" }
	}) -join ", "
	Close-Prompt $top $Script:PickHeight $title $(if (-not $done) { "cancelled" } elseif ($picked) { $picked } else { "none" })
	$done
}

# ---------------------------------------------------------------- helpers
$Script:Notes = @()
function Add-Note($msg) { $Script:Notes += $msg }

# Run git; throw with its output when it fails
function Invoke-Git {
	$old = $ErrorActionPreference; $ErrorActionPreference = "Continue"
	try { $out = & git @args 2>&1 | ForEach-Object { "$_" } } finally { $ErrorActionPreference = $old }
	if ($LASTEXITCODE -ne 0) { throw "git $($args -join ' ') failed:`n$($out -join "`n")" }
	$out
}

function Read-Conf($file) {
	$conf = @{}
	if (Test-Path $file) {
		foreach ($line in Get-Content $file) {
			if ($line -match '^\s*([\w.-]+)\s*=\s*(.*?)\s*$') { $conf[$Matches[1]] = $Matches[2] }
		}
	}
	$conf
}
function Write-Lines($file, [string[]]$lines) {
	New-Item -ItemType Directory -Force (Split-Path $file) | Out-Null
	[IO.File]::WriteAllLines($file, $lines) # UTF-8 without BOM
}
function Split-List($s) { @(($s -split ',') | ForEach-Object { $_.Trim() } | Where-Object { $_ }) }

# Pack files: "a | b | c" tables and the whitespace-separated lock
function Read-Table($file, [string[]]$cols) {
	foreach ($line in Get-Content $file -Encoding UTF8) {
		if ($line -match '^\s*(#|$)') { continue }
		$parts = @($line -split '\|' | ForEach-Object { $_.Trim() })
		$o = [ordered]@{}
		for ($i = 0; $i -lt $cols.Count; $i++) { $o[$cols[$i]] = $(if ($i -lt $parts.Count) { $parts[$i] } else { "" }) }
		[pscustomobject]$o
	}
}
function Read-Lock($file) {
	foreach ($line in Get-Content $file -Encoding UTF8) {
		if ($line -match '^\s*(#|$)') { continue }
		$p = @($line.Trim() -split '\s+')
		[pscustomobject]@{
			Name = $p[0]; Groups = Split-List $p[1]; Repo = $p[2]; Commit = $p[3]; Path = $p[4]
			Include = $(if ($p.Count -gt 5) { Split-List $p[5] } else { @() })
		}
	}
}

# Is a skill visible in a mode? Core skills always are.
function Test-Visible($skill, $mode) {
	if ($skill.Groups -contains "core") { return $true }
	$m = $Modes | Where-Object Id -eq $mode | Select-Object -First 1
	if (-not $m) { return $true }
	if ($m.Groups -eq "*") { return $true }
	$mg = Split-List $m.Groups
	[bool](@($skill.Groups | Where-Object { $mg -contains $_ }).Count)
}

# Links: junctions on Windows (no admin needed)
function Get-LinkTarget($path) {
	$item = Get-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
	if (-not $item -or -not ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) { return $null }
	$t = @($item.Target)[0]
	if (-not $t) { return "?" }
	[IO.Path]::GetFullPath([IO.Path]::Combine((Split-Path $path), $t))
}
function Remove-Link($path) { cmd /c rmdir "$path" | Out-Null } # removes the link, never what it points to
function Test-Ours($path) {
	$t = Get-LinkTarget $path
	$t -and $t.StartsWith($StoreDir, [StringComparison]::OrdinalIgnoreCase)
}
function Set-Link($link, $target, $agentId) {
	if (Test-Path -LiteralPath $link) {
		$t = Get-LinkTarget $link
		if ($t -and $t -eq $target) { return }
		if ($t) {
			if (-not (Test-Ours $link)) { Add-Note "Replaced link $link (was -> $t)" }
			Remove-Link $link
		} else {
			$bak = Join-Path $StateDir "backups\$Stamp\$agentId"
			New-Item -ItemType Directory -Force $bak | Out-Null
			Move-Item -LiteralPath $link -Destination $bak
			Add-Note "Moved your existing $(Split-Path $link -Leaf) to $bak"
		}
	}
	New-Item -ItemType Directory -Force (Split-Path $link) | Out-Null
	New-Item -ItemType Junction -Path $link -Value $target | Out-Null
}

# The `stanler-skills` command: a small .cmd in ~\.local\bin that runs this script
function Install-Launcher {
	$bin = Join-Path $env:USERPROFILE ".local\bin"
	$launcher = Join-Path $bin "stanler-skills.cmd"
	$body = "@echo off`r`npowershell -NoProfile -ExecutionPolicy Bypass -File `"$PackDir\install.ps1`" %*`r`n"
	if (-not (Test-Path $launcher) -or (Get-Content $launcher -Raw) -ne $body) {
		New-Item -ItemType Directory -Force $bin | Out-Null
		[IO.File]::WriteAllText($launcher, $body)
	}
	$userPath = [Environment]::GetEnvironmentVariable("Path", "User")
	if (-not $env:STANLER_SKILLS_NO_PATH -and ($userPath -split ";") -notcontains $bin) {
		Add-Note "Added $bin to your PATH (open a new terminal to use stanler-skills)"
		[Environment]::SetEnvironmentVariable("Path", "$bin;$userPath", "User")
	}
}

# The rule block in an agent's global instructions file
function Set-RuleBlock($file, [bool]$on) {
	$text = if (Test-Path $file) { [IO.File]::ReadAllText($file) } else { "" }
	$pattern = "(?s)\r?\n?" + [regex]::Escape($RuleStart) + ".*?" + [regex]::Escape($RuleEnd) + "\r?\n?"
	$new = [regex]::Replace($text, $pattern, "`n").TrimEnd()
	if ($on) {
		$rule = ([IO.File]::ReadAllText((Join-Path $PackDir "rules\skills-rule.md"))).Trim()
		$new = ($(if ($new) { "$new`n`n" } else { "" })) + "$RuleStart`n$rule`n$RuleEnd"
	}
	if ($new) { $new += "`n" }
	if ($new -ne $text) {
		if (-not $new.Trim() -and -not (Test-Path $file)) { return }
		New-Item -ItemType Directory -Force (Split-Path $file) | Out-Null
		[IO.File]::WriteAllText($file, $new)
	}
}

# Memory group: install Obsidian, scaffold the vault, wire the SessionStart hook and rule blocks
function Install-Obsidian {
	if ($env:STANLER_SKILLS_OBSIDIAN -eq "off") { Write-Note "Obsidian: skipped (STANLER_SKILLS_OBSIDIAN=off)"; return }
	if ((Get-Command obsidian -ErrorAction SilentlyContinue) -or (Test-Path (Join-Path $env:LOCALAPPDATA "Programs\Obsidian\Obsidian.exe"))) { Write-Note "Obsidian: already installed"; return }
	if (-not (Get-Command winget -ErrorAction SilentlyContinue)) { Add-Note "Obsidian isn't installed and winget is missing: get it from https://obsidian.md/download"; return }
	winget list --id Obsidian.Obsidian --exact --accept-source-agreements | Out-Null
	if ($LASTEXITCODE -eq 0) { Write-Note "Obsidian: already installed"; return }
	$wa = @("install", "Obsidian.Obsidian", "--exact", "--silent", "--accept-package-agreements", "--accept-source-agreements")
	if ($env:STANLER_SKILLS_OBSIDIAN_DIR) { $wa += @("--location", $env:STANLER_SKILLS_OBSIDIAN_DIR) }
	Write-Note "Installing Obsidian with winget"
	& winget @wa | Out-Null
	if ($LASTEXITCODE -ne 0) { Add-Note "Obsidian install failed (winget exit $LASTEXITCODE): install it from https://obsidian.md/download" }
	else { Write-Note "Obsidian: installed" }
}
function Set-Vault([bool]$on) {
	if (-not (Get-Command node -ErrorAction SilentlyContinue)) { Add-Note "node not found: skipped the memory vault setup (winget install OpenJS.NodeJS.LTS, then run stanler-skills)"; return }
	$script = Join-Path $PackDir "scripts\setup-vault.mjs"
	$settings = Join-Path (Resolve-Home "~\.claude") "settings.json"
	$sel = if ($on) { $Script:SelAgents } else { @() }
	$keep = @($Agents | Where-Object { $_.Rules -and $sel -contains $_.Id } | ForEach-Object { Resolve-Home $_.Rules })
	$drop = @($Agents | Where-Object { $_.Rules -and $sel -notcontains $_.Id } | ForEach-Object { Resolve-Home $_.Rules })
	if ($on) {
		$a = @($script, "--vault", $VaultDir)
		if ($keep.Count) { $a += @("--rules", ($keep -join ",")) }
		if ($sel -contains "claude") { $a += @("--claude-settings", $settings) }
		foreach ($l in (& node @a 2>&1)) { Write-Note "$l" }
	}
	if ($drop.Count -or -not $on) {
		$a = @($script, "--remove", "--vault", $VaultDir, "--rules", ($drop -join ","))
		if (-not ($on -and $sel -contains "claude")) { $a += @("--claude-settings", $settings) }
		$out = & node @a 2>&1
		if (-not $on) { foreach ($l in $out) { Write-Note "$l" } }
	}
}

function Test-Claude { [bool](Get-Command claude -ErrorAction SilentlyContinue) }
function Invoke-Claude {
	$old = $ErrorActionPreference; $ErrorActionPreference = "Continue"
	try { $out = & claude @args 2>&1 | ForEach-Object { "$_" } } finally { $ErrorActionPreference = $old }
	[pscustomobject]@{ Ok = ($LASTEXITCODE -eq 0); Out = ($out -join "`n") }
}
# The reminder hook ships as a Claude Code plugin from this pack's own marketplace
function Set-ClaudeHook([bool]$on) {
	if (-not (Test-Claude)) { if ($on) { Add-Note "claude CLI not found: skipped the skill reminder hook" }; return }
	$markets = (Invoke-Claude plugin marketplace list).Out
	$hasMarket = $markets -match 'stanler-skills'
	if ($on) {
		if (-not $hasMarket) {
			$r = Invoke-Claude plugin marketplace add "$PackDir"
			if (-not $r.Ok) { Add-Note "Couldn't add the stanler-skills marketplace: $($r.Out)"; return }
		} else { Invoke-Claude plugin marketplace update stanler-skills | Out-Null }
		$r = Invoke-Claude plugin install "stanler-skills@stanler-skills"
		if (-not $r.Ok -and $r.Out -notmatch 'already') { Add-Note "Couldn't install the reminder hook plugin: $($r.Out)" }
	} elseif ($hasMarket) {
		Invoke-Claude plugin uninstall "stanler-skills@stanler-skills" | Out-Null
		Invoke-Claude plugin marketplace remove stanler-skills | Out-Null
	}
}

# ---------------------------------------------------------------- fetching
# One cache repo per source repo: shallow, blob-less, sparse; checked out at the pinned commit.
function Update-Repo($repo, $commit, $skills) {
	$dir = Join-Path $CacheDir ($repo -replace '/', '__')
	if (-not (Test-Path (Join-Path $dir ".git"))) {
		New-Item -ItemType Directory -Force $dir | Out-Null
		Invoke-Git -C $dir init -q | Out-Null
		Invoke-Git -C $dir remote add origin "https://github.com/$repo.git" | Out-Null
	}
	$patterns = @()
	$full = $false
	foreach ($s in $skills) {
		if ($s.Path -eq ".") {
			$inc = @($s.Include | Where-Object { -not $_.StartsWith("!") })
			$exc = @($s.Include | Where-Object { $_.StartsWith("!") })
			if ($inc.Count) { $patterns += $inc | ForEach-Object { "/$_" } }
			elseif ($exc.Count) { $patterns += "/*"; $patterns += $exc | ForEach-Object { "!/$($_.Substring(1))" } }
			else { $full = $true }
		} else { $patterns += "/$($s.Path)/" }
	}
	if ($full) { Invoke-Git -C $dir sparse-checkout disable | Out-Null }
	else { Invoke-Git -C $dir sparse-checkout set --no-cone @patterns | Out-Null }
	$head = $null
	try { $head = (Invoke-Git -C $dir rev-parse HEAD) | Select-Object -First 1 } catch {}
	if ($head -ne $commit) {
		# Checkout downloads the blobs too; both give up on a transfer that stalls for 60 s
		Invoke-Git -C $dir @Stall fetch -q --depth 1 --filter=blob:none origin $commit | Out-Null
		Invoke-Git -C $dir @Stall -c advice.detachedHead=false checkout -q --force FETCH_HEAD | Out-Null
	} else {
		Invoke-Git -C $dir -c advice.detachedHead=false checkout -q --force HEAD | Out-Null # re-apply sparse patterns
	}
	$dir
}
function Copy-Skill($skill, $src) {
	$dest = Join-Path $StoreDir $skill.Name
	if (Test-Path $dest) { Remove-Item -LiteralPath $dest -Recurse -Force }
	New-Item -ItemType Directory -Force $dest | Out-Null
	if ($skill.Path -eq ".") {
		$inc = @($skill.Include | Where-Object { -not $_.StartsWith("!") })
		$exc = @($skill.Include | Where-Object { $_.StartsWith("!") } | ForEach-Object { $_.Substring(1) })
		$entries = Get-ChildItem -LiteralPath $src -Force | Where-Object {
			if ($inc.Count) { $inc -contains $_.Name }
			else { -not ($_.PSIsContainer -and $_.Name.StartsWith(".")) -and $exc -notcontains $_.Name }
		}
	} else {
		$from = Join-Path $src ($skill.Path -replace '/', '\')
		if (-not (Test-Path (Join-Path $from "SKILL.md"))) { throw "$($skill.Name): no SKILL.md at $($skill.Repo)/$($skill.Path)" }
		$entries = Get-ChildItem -LiteralPath $from -Force
	}
	foreach ($e in $entries) { Copy-Item -LiteralPath $e.FullName -Destination $dest -Recurse -Force }
	# Never record a skill as installed without its SKILL.md
	if (-not (Test-Path (Join-Path $dest "SKILL.md"))) {
		Remove-Item -LiteralPath $dest -Recurse -Force
		throw "$($skill.Name): no SKILL.md at $($skill.Repo)/$($skill.Path)"
	}
}

# ================================================================ pack
# Use the clone this script is in, or clone/pull ~\.stanler-skills\pack
function Get-Pack {
	if ($PSScriptRoot -and (Test-Path (Join-Path $PSScriptRoot "skills.lock"))) {
		$Script:PackDir = $PSScriptRoot
		$Script:Managed = $PSScriptRoot -eq (Join-Path $StateDir "pack")
	} else {
		$Script:PackDir = Join-Path $StateDir "pack"; $Script:Managed = $true
	}
	if (-not $Managed) { return "local clone $PackDir" }
	if (-not (Get-Command git -ErrorAction SilentlyContinue)) { throw "git is required: winget install Git.Git, then run this again" }
	if (Test-Path (Join-Path $PackDir ".git")) {
		Invoke-Git -C $PackDir pull -q --ff-only | Out-Null; "pulled"
	} else {
		New-Item -ItemType Directory -Force $StateDir | Out-Null
		Invoke-Git clone -q $RepoUrl $PackDir | Out-Null; "cloned"
	}
}

# ================================================================ run
if (-not (Get-Command git -ErrorAction SilentlyContinue)) { throw "git is required: winget install Git.Git, then run this again" }
$packState = Get-Pack
$Groups = @(Read-Table (Join-Path $PackDir "groups.conf") Id, Label, Hint)
$Modes = @(Read-Table (Join-Path $PackDir "modes.conf") Id, Label, Groups, Hint)
$Lock = @(Read-Lock (Join-Path $PackDir "skills.lock"))
$Settings = Read-Conf $SettingsFile
$Installed = Read-Conf $InstalledFile # name = commit
$Mode = if ($Settings.mode) { $Settings.mode } else { "all" }
$VaultDir = if ($env:STANLER_SKILLS_VAULT) { Resolve-Home $env:STANLER_SKILLS_VAULT } elseif ($Settings.vault) { $Settings.vault } else { Join-Path $env:USERPROFILE "Vault" }

function Save-Settings {
	Write-Lines $SettingsFile @(
		"# stanler-skills settings. Written by the installer; edit, then run stanler-skills."
		"groups = $($Script:SelGroups -join ',')"
		"skills = $($Script:Picked -join ',')"
		"known = $($Script:Known -join ',')"
		"seen = $(($Groups | ForEach-Object Id) -join ',')"
		"agents = $($Script:SelAgents -join ',')"
		"mode = $Script:Mode"
		"hook = $Script:Hook"
		"vault = $(if ($Script:UseVault -or $Settings.vault) { $Script:VaultDir })"
	)
}
function Save-Installed {
	$lines = @("# Skills in the store and the commit they came from. Written by the installer.")
	foreach ($k in ($Script:Installed.Keys | Sort-Object)) { $lines += "$k = $($Script:Installed[$k])" }
	Write-Lines $InstalledFile $lines
}

# Link visible skills into each selected agent's folder; unlink everything else of ours
function Sync-Links {
	foreach ($a in $Agents) {
		$dir = Resolve-Home $a.Skills
		$on = $Script:SelAgents -contains $a.Id
		$want = @{}
		if ($on) {
			foreach ($s in $Lock) {
				if ($Script:Installed.ContainsKey($s.Name) -and (Test-Visible $s $Script:Mode)) { $want[$s.Name] = $true }
			}
		}
		if (Test-Path $dir) {
			foreach ($e in Get-ChildItem -LiteralPath $dir -Force -Directory) {
				if ((Test-Ours $e.FullName) -and -not $want.ContainsKey($e.Name)) { Remove-Link $e.FullName }
			}
		}
		foreach ($n in $want.Keys) { Set-Link (Join-Path $dir $n) (Join-Path $StoreDir $n) $a.Id }
	}
}

function Show-Mode {
	$m = $Modes | Where-Object Id -eq $Mode | Select-Object -First 1
	Write-Host "Mode: $Mode$(if ($m) { " ($($m.Hint))" })"
	$vis = @($Lock | Where-Object { $Installed.ContainsKey($_.Name) -and (Test-Visible $_ $Mode) } | ForEach-Object Name)
	$hid = @($Lock | Where-Object { $Installed.ContainsKey($_.Name) -and -not (Test-Visible $_ $Mode) } | ForEach-Object Name)
	Write-Host "Visible ($($vis.Count)): $($vis -join ', ')"
	if ($hid.Count) { Write-Host "Hidden in this mode ($($hid.Count)): $($hid -join ', ')" }
	Write-Host "Modes: $(($Modes | ForEach-Object Id) -join ', ')   switch: stanler-skills mode <name>"
}

# ---------------------------------------------------------------- mode
if ($Cmd -eq "mode") {
	if (-not (Test-Path $SettingsFile)) { throw "stanler-skills isn't installed yet: run it without arguments first" }
	$Script:SelGroups = Split-List $Settings.groups; $Script:SelAgents = Split-List $Settings.agents; $Script:Picked = Split-List $Settings.skills; $Script:Known = Split-List $Settings.known
	$Script:Hook = if ($Settings.hook) { $Settings.hook } else { "smart" }
	if (-not $ModeArg -and -not $ShowOnly -and (Test-Interactive)) {
		Write-Intro "stanler-skills: mode"
		$opts = @($Modes | ForEach-Object { "{0,-10} {1}" -f $_.Label, $_.Hint })
		$start = [Math]::Max(0, [array]::IndexOf(@($Modes | ForEach-Object Id), $Mode))
		$c = Select-One "Which skills should agents see?" $opts $start
		if ($c -lt 0) { Write-Outro "Mode unchanged: $Mode"; return }
		$ModeArg = $Modes[$c].Id
	}
	if (-not $ModeArg) { Show-Mode; return }
	if (-not ($Modes | Where-Object Id -eq $ModeArg)) { throw "Unknown mode: $ModeArg. Modes: $(($Modes | ForEach-Object Id) -join ', ')" }
	$Mode = $ModeArg; $Script:Mode = $ModeArg
	Sync-Links
	Save-Settings
	Show-Mode
	Write-Host "New agent sessions use this mode."
	foreach ($n in $Notes) { Write-Host "  $n" }
	return
}

# ---------------------------------------------------------------- list
if ($Cmd -eq "list") {
	foreach ($g in $Groups) {
		Write-Host ""; Write-Host "$($g.Label)  " -ForegroundColor Cyan -NoNewline; Write-Host $g.Hint -ForegroundColor DarkGray
		foreach ($s in $Lock | Where-Object { $_.Groups -contains $g.Id }) {
			$state = if (-not $Installed.ContainsKey($s.Name)) { "  not installed" } elseif (Test-Visible $s $Mode) { "+ visible" } else { "- hidden" }
			Write-Host ("  {0,-16} {1,-32} {2}" -f $state, $s.Name, $s.Repo) -ForegroundColor $(if ($state -eq "+ visible") { "Green" } else { "Gray" })
		}
	}
	Write-Host ""; Write-Host "Mode: $Mode. Always visible: $(($Lock | Where-Object { $_.Groups -contains 'core' } | ForEach-Object Name) -join ', ')"
	return
}

# ---------------------------------------------------------------- uninstall
if ($Cmd -eq "uninstall") {
	Write-Intro "stanler-skills: uninstall"
	$items = @(
		[pscustomobject]@{ Key = "vault"; Label = "Memory vault wiring"; Hint = "SessionStart hook + vault block in rules files (the vault and Obsidian stay)"; Checked = $true }
		[pscustomobject]@{ Key = "links"; Label = "Skill links"; Hint = "in every agent's skills folder"; Checked = $true }
		[pscustomobject]@{ Key = "rules"; Label = "Skills rule"; Hint = "the stanler-skills block in CLAUDE.md / AGENTS.md / GEMINI.md"; Checked = $true }
		[pscustomobject]@{ Key = "hook"; Label = "Reminder hook"; Hint = "Claude Code plugin stanler-skills"; Checked = $true }
		[pscustomobject]@{ Key = "command"; Label = "stanler-skills command"; Hint = "~\.local\bin\stanler-skills.cmd"; Checked = $true }
		[pscustomobject]@{ Key = "data"; Label = "Downloaded skills and settings"; Hint = "$StateDir (backups kept)"; Checked = $true }
	)
	if (Test-Interactive) { if (-not (Select-Many "Remove what?" $items)) { Write-Outro "Nothing removed"; return } }
	$on = @{}; foreach ($it in $items) { $on[$it.Key] = $it.Checked }
	if ($on.vault) { Set-Vault $false; Step "Memory vault wiring removed" }
	if ($on.links) {
		foreach ($a in $Agents) {
			$dir = Resolve-Home $a.Skills
			if (Test-Path $dir) { Get-ChildItem -LiteralPath $dir -Force -Directory | Where-Object { Test-Ours $_.FullName } | ForEach-Object { Remove-Link $_.FullName } }
		}
		Step "Skill links removed"
	}
	if ($on.rules) { foreach ($a in $Agents) { if ($a.Rules -and (Test-Path (Resolve-Home $a.Rules))) { Set-RuleBlock (Resolve-Home $a.Rules) $false } }; Step "Rule blocks removed" }
	if ($on.hook) { Set-ClaudeHook $false; Step "Reminder hook removed" }
	if ($on.command) { Remove-Item (Join-Path $env:USERPROFILE ".local\bin\stanler-skills.cmd") -ErrorAction SilentlyContinue; Step "Command removed" }
	if ($on.data) {
		if (-not $on.links) { Write-Note "Kept the data: skill links still point into it" }
		else {
			foreach ($d in "store", "cache", "settings.conf", "installed.conf") { $p = Join-Path $StateDir $d; if (Test-Path $p) { Remove-Item -LiteralPath $p -Recurse -Force } }
			if ($Managed) { Write-Note "The pack clone stays at $PackDir (this script runs from it); delete it by hand" }
			Step "Downloaded skills and settings removed"
		}
	}
	foreach ($n in $Notes) { Write-Note $n }
	Write-Outro "Uninstalled"
	return
}

# ---------------------------------------------------------------- install / sync / update
Write-Intro "stanler-skills"
Write-Note "Pack: $packState"
$first = -not (Test-Path $SettingsFile)
$ask = ($first -or $Cmd -eq "update") -and (Test-Interactive)

# Skills. Saved as the exact skills you ticked ("skills") and every skill you were shown ("known").
# A skill added to the pack later is on when you use one of its groups ("groups"), off otherwise.
$saved = Split-List $Settings.groups; $seen = Split-List $Settings.seen
$savedSkills = Split-List $Settings.skills; $known = Split-List $Settings.known
$envGroups = Split-List $env:STANLER_SKILLS_GROUPS; $envSkip = Split-List $env:STANLER_SKILLS_SKIP
$on = @{}
foreach ($s in $Lock | Where-Object { $_.Groups -notcontains "core" }) {
	$inUse = { param($ids) @($s.Groups | Where-Object { $ids -contains $_ -or $ids -contains "all" }).Count -gt 0 }
	$on[$s.Name] = if ($envGroups.Count) { (& $inUse $envGroups) -and ($envSkip -notcontains $s.Name) }
		elseif ($first) { $true }
		elseif ($known -contains $s.Name) { $savedSkills -contains $s.Name }
		else { (& $inUse $saved) -or @($s.Groups | Where-Object { $seen -notcontains $_ }).Count -gt 0 }
}
if ($ask -and -not $envGroups.Count) {
	$hints = @{}; foreach ($h in Read-Table (Join-Path $PackDir "hints.conf") Name, Hint) { $hints[$h.Name] = $h.Hint }
	$tree = @(foreach ($g in $Groups) {
		[pscustomobject]@{ Id = $g.Id; Label = $g.Label; Hint = $g.Hint; Skills = @($Lock | Where-Object { $_.Groups -contains $g.Id } | ForEach-Object Name) }
	})
	if (-not (Select-Skills "Which skills do you want?" $tree $on $hints)) { Write-Outro "Cancelled, nothing changed"; return }
}
# A group is in use when it has a ticked skill of its own (shared ones like prototype don't count)
$SelGroups = @($Groups | Where-Object { $g = $_.Id; @($Lock | Where-Object { $_.Groups.Count -eq 1 -and $_.Groups -contains $g -and $on[$_.Name] }).Count } | ForEach-Object Id)
$Script:Picked = @($Lock | Where-Object { $on[$_.Name] } | ForEach-Object Name)
$Script:Known = @($Lock | Where-Object { $_.Groups -notcontains "core" } | ForEach-Object Name)

# Agents
$savedAgents = Split-List $Settings.agents
$agentItems = @()
foreach ($a in $Agents) {
	$checked = if ($first) { ($a.Id -eq "claude") -or (Test-Path (Resolve-Home $a.Home)) } else { $savedAgents -contains $a.Id }
	$agentItems += [pscustomobject]@{ Id = $a.Id; Label = $a.Label; Hint = $a.Skills; Checked = $checked }
}
if ($env:STANLER_SKILLS_AGENTS) {
	$want = Split-List $env:STANLER_SKILLS_AGENTS
	foreach ($it in $agentItems) { $it.Checked = ($want -contains "all") -or ($want -contains $it.Id) }
} elseif ($ask) {
	if (-not (Select-Many "Which agents should get the skills?" $agentItems)) { Write-Outro "Cancelled, nothing changed"; return }
}
$SelAgents = @($agentItems | Where-Object Checked | ForEach-Object Id)

# Reminder hook (Claude Code)
$Hook = if ($env:STANLER_SKILLS_HOOK) { $env:STANLER_SKILLS_HOOK } elseif ($Settings.hook) { $Settings.hook } else { "smart" }
if ($ask -and -not $env:STANLER_SKILLS_HOOK -and $SelAgents -contains "claude") {
	$hooks = @("smart", "always", "off")
	$c = Select-One "Remind Claude to check its skills on each prompt?" @(
		"Smart     skip short replies like 'yes' or 'continue' (~25 tokens a prompt)"
		"Always    every prompt"
		"Off       rely on the CLAUDE.md rule only"
	) ([Math]::Max(0, [array]::IndexOf($hooks, $Hook)))
	if ($c -lt 0) { Write-Outro "Cancelled, nothing changed"; return }
	$Hook = $hooks[$c]
}

# Skills: core + every ticked skill
$wanted = @($Lock | Where-Object { $_.Groups -contains "core" -or $on[$_.Name] })
Step "Fetching $($wanted.Count) skills"
New-Item -ItemType Directory -Force $StoreDir, $CacheDir | Out-Null
$local = @($wanted | Where-Object Repo -eq "local")
foreach ($s in $local) { Copy-Skill $s $PackDir; $Installed[$s.Name] = "local" }
$remote = @($wanted | Where-Object { $_.Repo -ne "local" })
$failed = @()
foreach ($grp in $remote | Group-Object Repo, Commit) {
	$skills = @($grp.Group)
	$todo = @($skills | Where-Object { $Installed[$_.Name] -ne $_.Commit -or -not (Test-Path (Join-Path $StoreDir $_.Name)) })
	if (-not $todo.Count) { continue }
	Write-Note "$($skills[0].Repo)  $($todo.Name -join ', ')"
	try {
		try { $dir = Update-Repo $skills[0].Repo $skills[0].Commit $skills }
		catch {
			Write-Note "  retrying $($skills[0].Repo)"
			Remove-Item -LiteralPath (Join-Path $CacheDir ($skills[0].Repo -replace '/', '__')) -Recurse -Force -ErrorAction SilentlyContinue
			$dir = Update-Repo $skills[0].Repo $skills[0].Commit $skills
		}
		foreach ($s in $todo) { Copy-Skill $s $dir; $Installed[$s.Name] = $s.Commit }
		Remove-Item -LiteralPath $dir -Recurse -Force # a pinned commit is cheap to fetch again
	} catch {
		$failed += $todo.Name
		Add-Note "Failed: $($skills[0].Repo) ($($todo.Name -join ', ')): $($_.Exception.Message.Split("`n")[0])"
	}
}
# Drop skills no longer wanted (or no longer in the pack)
$dropped = @($Installed.Keys | Where-Object { $n = $_; -not ($wanted | Where-Object Name -eq $n) })
foreach ($n in $dropped) { $Installed.Remove($n) }
Save-Installed
if (-not ($Modes | Where-Object Id -eq $Mode)) { $Mode = "all" }

Step "Linking skills for mode '$Mode'"
Sync-Links # unlinks dropped skills first, so deleting them below can't follow a link
foreach ($n in $dropped) { $p = Join-Path $StoreDir $n; if (Test-Path $p) { Remove-Item -LiteralPath $p -Recurse -Force } }
if ($dropped.Count) { Write-Note "Removed: $($dropped -join ', ')" }
foreach ($a in $Agents) {
	$on = $SelAgents -contains $a.Id
	if ($on) { Write-Note "$($a.Label): $(Resolve-Home $a.Skills)" }
	if ($a.Rules) { Set-RuleBlock (Resolve-Home $a.Rules) $on }
	elseif ($on) { Add-Note "$($a.Label) has no global rules file: paste rules\skills-rule.md into Cursor Settings > Rules > User Rules" }
}
Step "Skill rule added to: $(@($Agents | Where-Object { $SelAgents -contains $_.Id -and $_.Rules } | ForEach-Object { $_.Rules }) -join ', ')"

if ($SelAgents -contains "claude") {
	Step "Reminder hook: $Hook"
	Set-ClaudeHook ($Hook -ne "off")
} else { Set-ClaudeHook $false }

$Script:VaultDir = $VaultDir
$Script:UseVault = @($Lock | Where-Object { $_.Groups -contains "memory" -and $Script:Picked -contains $_.Name }).Count -gt 0
if ($Script:UseVault) {
	if ($ask -and -not $env:STANLER_SKILLS_VAULT -and -not $Settings.vault) {
		$r = Read-Host "$($G.Bar)  Memory vault folder [$VaultDir]"
		if ($r -and $r.Trim()) { $VaultDir = Resolve-Home $r.Trim(); $Script:VaultDir = $VaultDir }
	}
	Step "Memory vault: $VaultDir"
	Install-Obsidian
	Set-Vault $true
} elseif ($Settings.vault) { Set-Vault $false }

Install-Launcher
Save-Settings

Write-Gap
foreach ($n in $Notes) { Write-Note $n }
$vis = @($Lock | Where-Object { $Installed.ContainsKey($_.Name) -and (Test-Visible $_ $Mode) }).Count
if ($failed.Count) { Write-Outro "Done with errors: $($failed.Count) skills failed (see above). Mode '$Mode': $vis skills visible." }
else { Write-Outro "Done. Mode '$Mode': $vis of $($Installed.Count) skills visible. Switch with: stanler-skills mode" }
