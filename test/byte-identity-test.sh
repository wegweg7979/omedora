#!/bin/bash
#
# Byte-identity audit: the omedora stack must touch upstream files ADDITIVELY.
#
# Omedora is a port that layers on top of an upstream omarchy-4 pin tag. To keep
# the rebase surface small and the upstream contract honest, our changes to
# files that ALSO exist upstream are constrained: every modified upstream file's
# diff against the pin must be ADDITIVE-ONLY (new lines, no deleted lines),
# EXCEPT for a small, explicitly documented per-file allowlist of deleted lines.
#
# The only legitimate deletions are the documented "if/else relocations": a few
# install/update scripts wrap an upstream action in a distro gate
#   -  <upstream unconditional action>
#   +  if fedora; then <fedora variant>; else <the same upstream action>; fi
# so the original UNCONDITIONAL line is deleted and re-added inside the Arch
# (else) branch. We allowlist exactly those deleted line texts, per file, so the
# relocation is permitted but a NEW, undocumented deletion (e.g. someone quietly
# dropping an upstream behavior) trips the audit.
#
# shell/ carries ONE port patch: MenuModel.js's Fedora branch of the menu's
# package guards, which answers them through the Fedora package map instead of
# pacman (the earlier Background.qml updatesEnabled guard was dropped once
# quickshell 0.3.0 was vendored). The rest of CARRIED below is shell FEATURE
# patches: deliberate behaviour changes pending upstreaming, not Fedora gating.
# All of them are exempt from the additive-only rule but must be listed with a
# rationale so the divergence stays documented; the audit still reports how
# many upstream lines each drops.
#
# Maintenance: when you add a NEW gated relocation that deletes an upstream line,
# add the deleted line text to ALLOW["<path>"] below with a one-line note. When
# the pin tag rotates (rebase), the test re-derives it from architecture.md, so
# no edit is needed here unless the relocation set itself changes.
#
# Runs in CI (L1 job). Pure git + bash; no container.

set -euo pipefail

. "$(dirname -- "${BASH_SOURCE[0]}")/helpers.sh"

REPO=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
cd "$REPO"

# --- resolve the upstream pin tag --------------------------------------------
# Single source of truth: omedora/architecture.md records the current pin so the
# audit auto-tracks rebases. Allow an override for local experiments.
PIN="${OMEDORA_BASE_TAG:-}"
if [[ -z $PIN ]]; then
  PIN=$(grep -oE 'omedora-base-[0-9]+-omarchy4-[0-9a-f]+' omedora/architecture.md | head -1 || true)
fi
if [[ -z $PIN ]]; then
  fail "could not determine the upstream pin tag (set OMEDORA_BASE_TAG or fix omedora/architecture.md)"
fi
if ! git rev-parse -q --verify "refs/tags/$PIN" >/dev/null 2>&1 && ! git rev-parse -q --verify "$PIN" >/dev/null 2>&1; then
  # In a shallow CI checkout the pin tag may be absent. Skip rather than fail so
  # the gate is a no-op where it can't run, and meaningful where it can.
  pass "# SKIP byte-identity audit: pin '$PIN' not present in this checkout (shallow clone?)"
  exit 0
fi
echo "# auditing against pin: $PIN"

# --- per-file allowlist of PERMITTED deleted lines ---------------------------
# Key: repo-relative path. Value: newline-separated EXACT deleted line texts
# (leading whitespace significant; the diff '-' marker is stripped before
# matching). Every other deleted line in that file => audit failure. A file not
# listed here must be PURELY additive (zero deletions).
#
# Each entry is a documented if/else relocation: the upstream line moved into the
# Arch branch of a Fedora-gate, so it shows up as a deletion at the old site.
declare -A ALLOW

# Root README.md is intentionally replaced wholesale with Omedora's friendly,
# Fedora-facing landing page (the upstream file is a short Omarchy stub). Every
# upstream line is therefore a deletion; allowlist them all. The Omedora landing
# content lives in README.md; the omedora/ docs folder is indexed by omedora/README.md.
ALLOW["README.md"]='# Omarchy
Omarchy is a beautiful, fun & agentic Linux distribution by DHH.
Read more at [omarchy.org](https://omarchy.org).
The manual lives in [`manual/`](manual/), which is its authoritative source.
Omarchy is released under the [MIT License](https://opensource.org/licenses/MIT).'

ALLOW["bin/omarchy-provision-user"]='XDG_CURRENT_DESKTOP= xdg-mime default google-chrome.desktop \
  text/html x-scheme-handler/http x-scheme-handler/https x-scheme-handler/about x-scheme-handler/unknown'

# omarchy-system-lock: the upstream lock call moved verbatim into the Arch arm
# of a distro branch so Fedora can read the shell's answer (ok / missing-pam /
# failed) and surface a refused lock instead of silently doing nothing
# (GitHub AndrewGaspar/omedora#9). Unwind if upstream starts checking the
# answer itself.
ALLOW["bin/omarchy-system-lock"]='omarchy-shell lock lock >/dev/null'

# printer-discovery migration: the bare `systemctl daemon-reload` /
# `try-reload-or-restart` moved one level deeper under a /run/systemd/system
# guard (verbatim) so CI containers without a system bus skip the reload.
# Real machines always have the directory; their behavior is unchanged.
ALLOW["migrations/1787815267.sh"]='  sudo systemctl daemon-reload
  sudo systemctl try-reload-or-restart cups.service'

# omarchy-install-ai-cli: Fedora has no agent packages, so the install step
# moves into the else arm of a distro branch whose Fedora arm installs the agent
# with mise (bin/fedora/install-ai-cli). The line is re-added, indented.
ALLOW["bin/omarchy-install-ai-cli"]='omarchy-pkg-add-curated "$package" || exit'

ALLOW["bin/omarchy-update"]='if [[ -z ${OMARCHY_UPDATE_LOGGED:-} ]]; then
trap '"'"'echo ""; echo -e "\033[0;31m$(omarchy-i18n update.failed)\n\n$(omarchy-i18n update.failedReview)\n\n$(omarchy-i18n update.failedHelp https://omarchy.org/discord)\033[0m"'"'"' ERR'

# omarchy-update-confirm: the release-notes URL becomes a per-distro variable so
# Fedora links Omedora's releases; the Arch URL is unchanged.
ALLOW["bin/omarchy-update-confirm"]='  "$(omarchy-i18n update.whatsNew "https://github.com/omacom/omarchy/releases/latest")"'

# omarchy-update-restart: the kernel ownership probe goes through
# pkg_owns_file (pacman -Qo verbatim on Arch, rpm -qf on Fedora).
ALLOW["bin/omarchy-update-restart"]='    pacman -Qo -- "$kernel_modules_path/$running_kernel/modules.builtin" &>/dev/null; then'

# omarchy-debug: the inline expac/pacman package-list moved into the Arch arm of
# a distro case (verbatim) so Fedora can use rpm/dnf; the heredoc now prints
# $PKG_LIST.
ALLOW["bin/omarchy-debug"]='$({ expac -S '"'"'%n %v (%r)'"'"' $(pacman -Qqe) 2>/dev/null; comm -13 <(pacman -Sql | sort) <(pacman -Qqe | sort) | xargs -r expac -Q '"'"'%n %v (AUR)'"'"'; } | sort)'

# The About (fastfetch) OS line is brand-aware on Fedora (shows the Omedora +
# Fedora versions); the Arch branch reproduces the upstream line verbatim.
ALLOW["etc/fastfetch/config.jsonc"]='      "text": "version=$(omarchy-version) && echo \"Omarchy $version\""'

# Carried from upstream omarchy commit e8939ed9 ("Make webapps profile-aware for
# Chromium browsers"), cherry-picked AHEAD of the current pin. That commit
# reworks omarchy-launch-webapp: it adds profile-aware Exec resolution and in
# doing so drops the old single-arg `# omarchy:args=<url>` metadata line and the
# old single-line `exec setsid uwsm-app -- ...` launcher. These are upstream
# deletions, not omedora ones. Unwind this entry when the pin rotates past
# e8939ed9 (the deletions become part of the pin baseline and stop showing here).
ALLOW["bin/omarchy-launch-webapp"]='# omarchy:args=<url>
if ! omarchy-cmd-browser-handoff "$browser_exec" --app="$1" "${@:2}"; then
  exec setsid uwsm-app -- "$browser_exec" --app="$1" "${@:2}"'



# Two relocations in the menu data, combined under one key (a bash assoc array
# overwrites on a second assignment to the same key, so both deleted lines
# must share one value, newline-separated):
#  1. The Menu > Install > AUR entry gains a `when` distro gate so it hides on
#     Fedora (the AUR doesn't exist there). Editing the line deletes the
#     ungated upstream original. Unwind if the entry is dropped/repurposed.
#  2. The Menu > Update entry is rebranded Omarchy -> Omedora (user-facing
#     label). learn.omarchy keeps "Omarchy" (it is the actual Omarchy manual).
#     Unwind if the pin ever ships an Omedora-branded menu.
#  3. Menu > Install > AI > Desktop > Claude Desktop gains a `when` distro gate:
#     claude-desktop has no Fedora package. Unwind if one appears.
#  4. Setup > Defaults > Dictation > Superwhisper gains a `when` distro gate:
#     superwhisper-bin is skip-mapped, so its installer would die running
#     /usr/share/superwhisper/setup-user. Unwind if Fedora gets a package.
#  5. Install and Setup > Defaults rows whose app has no Fedora source (every
#     package they install is skip-mapped in install/packages/fedora.toml, or
#     its installer needs one, e.g. umu-launcher, dropbox-cli, a DKMS module)
#     gain the same distro gate (`&&`-ed onto an existing `when`). A Setup >
#     Defaults browser/editor row stays visible on Fedora once that app's
#     command is installed (`|| omarchy-cmd-present <cmd>`), since selecting it
#     then installs nothing. test/menu-pkg-audit-test.sh keeps the set honest.
#     Unwind a row when its package gets a Fedora mapping.
#  6. Install > Style > Font rows whose Nerd Font Fedora doesn't package
#     (everything but Cascadia, which omedora-nerd-fonts ships) gain the same
#     distro gate. Unwind a row when omedora-nerd-fonts carries its family.
ALLOW["default/omarchy/omarchy-menu.jsonc"]='  "setup.default.browser.chrome": {"icon":"󰊯","label":"Chrome","checked":"[[ \"$(omarchy-default-browser)\" == \"chrome\" ]]","action":"omarchy-default-browser chrome"},
  "setup.default.browser.brave": {"icon":"󰖟","label":"Brave","checked":"[[ \"$(omarchy-default-browser)\" == \"brave\" ]]","action":"omarchy-default-browser brave"},
  "setup.default.browser.brave-origin": {"icon":"󰖟","label":"Brave Origin","checked":"[[ \"$(omarchy-default-browser)\" == \"brave-origin\" ]]","action":"omarchy-default-browser brave-origin"},
  "setup.default.browser.edge": {"icon":"󰇩","label":"Edge","checked":"[[ \"$(omarchy-default-browser)\" == \"edge\" ]]","action":"omarchy-default-browser edge"},
  "setup.default.browser.zen": {"icon":"󰖟","label":"Zen","checked":"[[ \"$(omarchy-default-browser)\" == \"zen\" ]]","action":"omarchy-default-browser zen"},
  "setup.default.dictation.superwhisper": {"icon":"","label":"Superwhisper","checked":"[[ \"$(omarchy-default-dictation)\" == \"superwhisper\" ]]","action":"omarchy-default-dictation superwhisper"},
  "setup.default.editor.vscode": {"icon":"","label":"VSCode","checked":"[[ \"$(omarchy-default-editor)\" == \"code\" ]]","action":"omarchy-default-editor code"},
  "setup.default.editor.cursor": {"icon":"","iconFont":"omarchy","label":"Grok Build","checked":"[[ \"$(omarchy-default-editor)\" == \"cursor\" ]]","action":"omarchy-default-editor cursor"},
  "setup.default.editor.zed": {"icon":"","label":"Zed","checked":"[[ \"$(omarchy-default-editor)\" == \"zeditor\" ]]","action":"omarchy-default-editor zed"},
  "setup.default.editor.sublime": {"icon":"","label":"Sublime Text","checked":"[[ \"$(omarchy-default-editor)\" == \"subl\" ]]","action":"omarchy-default-editor sublime_text"},
  "setup.default.editor.emacs": {"icon":" ","label":"Emacs","checked":"[[ \"$(omarchy-default-editor)\" == \"emacs\" ]]","action":"omarchy-default-editor emacs"},
  "install.style.font.meslo": {"icon":"","label":"Meslo LG Mono","action":"omarchy-install-font '"'"'Meslo LG Mono'"'"' ttf-meslo-nerd '"'"'MesloLGL Nerd Font'"'"'"},
  "install.style.font.fira": {"icon":"","label":"Fira Code","action":"omarchy-install-font '"'"'Fira Code'"'"' ttf-firacode-nerd '"'"'FiraCode Nerd Font'"'"'"},
  "install.style.font.victor": {"icon":"","label":"Victor Code","action":"omarchy-install-font '"'"'Victor Code'"'"' ttf-victor-mono-nerd '"'"'VictorMono Nerd Font'"'"'"},
  "install.style.font.bitstream": {"icon":"","label":"Bitstream Vera Mono","action":"omarchy-install-font '"'"'Bitstream Vera Code'"'"' ttf-bitstream-vera-mono-nerd '"'"'BitstromWera Nerd Font'"'"'"},
  "install.style.font.iosevka": {"icon":"","label":"Iosevka","action":"omarchy-install-font Iosevka ttf-iosevka-nerd '"'"'Iosevka Nerd Font Mono'"'"'"},
  "install.aur": {"icon":"󰣇","label":"AUR","action":"xdg-terminal-exec --app-id=org.omarchy.terminal omarchy-pkg-aur-install"},
  "install.browser.chrome": {"icon":"","label":"Chrome","disabled":"omarchy-pkg-present google-chrome","action":"omarchy-launch-floating-terminal-with-presentation '"'"'omarchy-install-browser chrome'"'"'"},
  "install.browser.edge": {"icon":"󰇩","label":"Edge","when":"omarchy-hw-x86","disabled":"omarchy-pkg-present microsoft-edge-stable-bin","action":"omarchy-launch-floating-terminal-with-presentation '"'"'omarchy-install-browser edge'"'"'"},
  "install.browser.brave": {"icon":"","label":"Brave","disabled":"omarchy-pkg-present brave-bin","action":"omarchy-launch-floating-terminal-with-presentation '"'"'omarchy-install-browser brave'"'"'"},
  "install.browser.brave-origin": {"icon":"","label":"Brave Origin","disabled":"omarchy-pkg-present brave-origin-bin","action":"omarchy-launch-floating-terminal-with-presentation '"'"'omarchy-install-browser brave-origin'"'"'"},
  "install.browser.zen": {"icon":"󰖟","label":"Zen","disabled":"omarchy-pkg-present zen-browser-bin","action":"omarchy-launch-floating-terminal-with-presentation '"'"'omarchy-install-browser zen'"'"'"},
  "install.service.1password": {"icon":"󰢁","label":"1Password","disabled":"omarchy-pkg-present 1password","action":"omarchy-launch-floating-terminal-with-presentation omarchy-install-service-1password"},
  "install.service.dropbox": {"icon":"","label":"Dropbox","when":"[[ $(getconf PAGESIZE) == 4096 ]] && omarchy-region-global","disabled":"omarchy-pkg-present dropbox","action":"omarchy-launch-floating-terminal-with-presentation omarchy-install-service-dropbox"},
  "install.service.nordvpn": {"icon":"󱇱","label":"NordVPN","when":"omarchy-region-global","disabled":"omarchy-pkg-present nordvpn-bin","action":"omarchy-launch-floating-terminal-with-presentation omarchy-install-service-nordvpn"},
  "install.service.notion": {"icon":"","label":"Notion","disabled":"omarchy-pkg-present notion-desktop","action":"omarchy-install-and-launch Notion notion-desktop com.notion.app.desktop.notion"},
  "install.service.once": {"icon":"󰏖","label":"ONCE","disabled":"omarchy-pkg-present once-bin","action":"omarchy-launch-floating-terminal-with-presentation omarchy-install-service-once"},
  "install.editor.vscode": {"icon":"","label":"VSCode","disabled":"omarchy-pkg-present visual-studio-code-bin","action":"omarchy-launch-floating-terminal-with-presentation omarchy-install-editor-vscode"},
  "install.editor.cursor": {"icon":"","iconFont":"omarchy","label":"Grok Build","when":"omarchy-region-global","disabled":"omarchy-pkg-present cursor-bin","action":"omarchy-install-and-launch '"'"'Grok Build'"'"' cursor-bin cursor"},
  "install.editor.zed": {"icon":"","label":"Zed","disabled":"omarchy-pkg-present zed","action":"omarchy-launch-floating-terminal-with-presentation omarchy-install-editor-zed"},
  "install.editor.sublime": {"icon":"","label":"Sublime Text","disabled":"omarchy-pkg-present sublime-text-4","action":"omarchy-install-and-launch '"'"'Sublime Text'"'"' sublime-text-4 sublime_text"},
  "install.editor.emacs": {"icon":" ","label":"Emacs","disabled":"omarchy-pkg-present omarchy-emacs","action":"omarchy-launch-floating-terminal-with-presentation omarchy-install-editor-emacs"},
  "install.ai.desktop.amp": {"icon":"","iconFont":"omarchy","label":"Amp Desktop","when":"omarchy-region-global","disabled":"omarchy-pkg-present amp-desktop-bin","action":"omarchy-install-and-launch '"'"'Amp Desktop'"'"' amp-desktop-bin amp-desktop"},
  "install.ai.desktop.chatgpt": {"icon":"","iconFont":"omarchy","label":"ChatGPT Desktop","when":"omarchy-region-global","disabled":"omarchy-pkg-present openai-codex-desktop","action":"omarchy-launch-floating-terminal-with-presentation omarchy-install-ai-chatgpt"},
  "install.ai.desktop.claude": {"icon":"","iconFont":"omarchy","label":"Claude Desktop","when":"omarchy-region-global","disabled":"omarchy-pkg-present claude-desktop","action":"omarchy-launch-floating-terminal-with-presentation omarchy-install-ai-claude"},
  "install.ai.desktop.grok-bot": {"icon":"","iconFont":"omarchy","label":"Grok Bot","when":"omarchy-region-global","disabled":"omarchy-pkg-present grok-bot","action":"omarchy-install-and-launch '"'"'Grok Bot'"'"' grok-bot grok-bot"},
  "install.ai.desktop.hermes": {"icon":"","iconFont":"omarchy","label":"Hermes Desktop","disabled":"omarchy-pkg-present hermes-desktop","action":"omarchy-launch-floating-terminal-with-presentation omarchy-install-ai-hermes"},
  "install.ai.desktop.lm-studio": {"icon":"","iconFont":"omarchy","label":"LM Studio","disabled":"omarchy-pkg-present lmstudio-bin","action":"omarchy-install-app '"'"'LM Studio'"'"' lmstudio-bin"},
  "install.ai.desktop.perplexity": {"icon":"","iconFont":"omarchy","label":"Perplexity","when":"omarchy-region-global","disabled":"omarchy-pkg-present perplexity","action":"omarchy-install-and-launch Perplexity perplexity perplexity"},
  "install.gaming.xbox-controllers": {"icon":"󰂯","label":"Xbox Controllers","disabled":"{ omarchy-pkg-present xpadneo || omarchy-pkg-present xpadneo-dkms; } && omarchy-apply-bluetooth-privacy --check","action":"omarchy-launch-floating-terminal-with-presentation omarchy-install-gaming-xbox-controllers"},
  "install.gaming.battlenet": {"icon":"","label":"Battle.net","when":"omarchy-hw-x86","disabled":"[[ -d $HOME/Games/battlenet ]]","action":"omarchy-launch-floating-terminal-with-presentation omarchy-install-gaming-battlenet"},
  "install.development.php.symfony": {"icon":"","label":"Symfony","disabled":"omarchy-pkg-present symfony-cli","action":"omarchy-launch-floating-terminal-with-presentation '"'"'omarchy-install-dev-env symfony'"'"'"},
  "update.omarchy": {"icon":"","iconFont":"omarchy","label":"Omarchy","action":"omarchy-launch-floating-terminal-with-presentation omarchy-update"},
  "setup.default.browser.ladybird": {"icon":"","iconFont":"omarchy","label":"Ladybird","checked":"[[ \"$(omarchy-default-browser)\" == \"ladybird\" ]]","action":"omarchy-default-browser ladybird"},
  "setup.default.dictation.hex": {"icon":"","label":"Hex","checked":"[[ \"$(omarchy-default-dictation)\" == \"hex\" ]]","action":"omarchy-default-dictation hex"},
  "setup.security.secure-boot": {"icon":"󰒃","label":"Secure Boot","when":"omarchy-pkg-present omarchy-boot-secure && { [[ $(omarchy-boot-backend) == \"systemd-boot\" ]] || omarchy-boot-switch --available; }","action":"omarchy-launch-floating-terminal-with-presentation omarchy-setup-security-secure-boot"},
  "install.style.font.maple": {"icon":"","label":"Maple Mono CN","disabled":"omarchy-pkg-present maplemono-nf-cn-basic || omarchy-pkg-present maplemono-nf-cn","action":"omarchy-install-font '"'"'Maple Mono CN'"'"' maplemono-nf-cn-basic '"'"'Maple Mono NF CN'"'"'"},
  "install.browser.ladybird": {"icon":"","iconFont":"omarchy","label":"Ladybird","disabled":"omarchy-pkg-present ladybird-bin","action":"omarchy-launch-floating-terminal-with-presentation '"'"'omarchy-install-browser ladybird'"'"'"},
  "install.service.dingtalk": {"icon":"󰍡","label":"DingTalk","when":"omarchy-hw-x86 && omarchy-region-cn","disabled":"omarchy-pkg-present dingtalk-bin","action":"omarchy-install-and-launch DingTalk dingtalk-bin dingtalk"},
  "install.service.wechat": {"icon":"󰘑","label":"WeChat","when":"omarchy-hw-x86","disabled":"omarchy-pkg-present wechat-bin","action":"omarchy-install-and-launch WeChat wechat-bin wechat"},
  "install.ai.desktop.antigravity": {"icon":"","iconFont":"omarchy","label":"Antigravity Desktop","when":"omarchy-region-global","disabled":"omarchy-pkg-present antigravity","action":"omarchy-install-and-launch '"'"'Antigravity Desktop'"'"' antigravity antigravity"},
  "install.cli.basecamp": {"icon":"","iconFont":"omarchy","label":"Basecamp","disabled":"omarchy-pkg-present basecamp-cli","action":"omarchy-launch-floating-terminal-with-presentation omarchy-install-cli-basecamp"},
  "install.cli.cloudflare": {"icon":"󰅟","label":"Cloudflare","disabled":"omarchy-pkg-present cloudflare-cli","action":"omarchy-launch-floating-terminal-with-presentation omarchy-pkg-add-curated cloudflare-cli"},
  "install.cli.hey": {"icon":"","iconFont":"omarchy","label":"HEY","disabled":"omarchy-pkg-present hey-cli","action":"omarchy-launch-floating-terminal-with-presentation omarchy-install-cli-hey"},
  "install.cli.hunk": {"icon":"","label":"Hunk","disabled":"omarchy-pkg-present hunk","action":"omarchy-launch-floating-terminal-with-presentation omarchy-pkg-add-curated hunk"},
  "install.ai.desktop.opencode": {"icon":"","iconFont":"omarchy","label":"OpenCode Desktop","disabled":"omarchy-pkg-present opencode-desktop","action":"omarchy-install-and-launch '"'"'OpenCode Desktop'"'"' opencode-desktop ai.opencode.desktop"},
  "install.gaming.epic": {"icon":"","iconFont":"omarchy","label":"Epic Games","when":"omarchy-hw-x86","disabled":"omarchy-pkg-present epic-games-launcher-bin","action":"omarchy-launch-floating-terminal-with-presentation omarchy-install-gaming-epic"},'
# --- the audit ---------------------------------------------------------------
# Modified upstream files = files that differ from the pin AND exist on the pin
# (so omedora-ADDED files like bin/omedora-* are out of scope — they have no
# upstream to diverge from).
# --- carried feature patches -------------------------------------------------
# Files Omedora changes ON PURPOSE beyond the port: shell features developed here
# and not (yet) merged upstream. Keyed by path; the value is the rationale that
# shows up in the audit output. Unwind an entry when the feature lands upstream
# (the next pin then carries it and the file drops out of the modified set —
# the stale-entry guard below says so).
# Upstream's route assertions for commands Omedora prunes are skipped, not
# deleted: each jq/pass pair moves inside an `if [ -x bin/<cmd> ]` guard, and the
# tokyo-night background case is guarded on a theme that ships no stills. A
# quoted heredoc because the jq filters carry single quotes.
IFS= read -r -d '' 'ALLOW[test/cli]' <<'ALLOW_CLI' || true
jq -e '.commands[] | select(.binary == "omarchy-install-gaming-xbox-cloud" and .route == "omarchy install gaming xbox-cloud" and .filename_route == "omarchy install gaming xbox cloud" and (.routes | index("omarchy install gaming xbox cloud")))' "$commands_json_file" >/dev/null
pass "Xbox Cloud installer keeps hyphenated canonical route"
jq -e '.commands[] | select(.binary == "omarchy-install-gaming-xbox-controllers" and .route == "omarchy install gaming xbox-controllers" and .filename_route == "omarchy install gaming xbox controllers" and (.routes | index("omarchy install gaming xbox controllers")))' "$commands_json_file" >/dev/null
pass "Xbox controller installer keeps hyphenated canonical route"
jq -e '.commands[] | select(.binary == "omarchy-remove-gaming-xbox-controllers" and .route == "omarchy remove gaming xbox-controllers" and .filename_route == "omarchy remove gaming xbox controllers" and (.routes | index("omarchy remove gaming xbox controllers")))' "$commands_json_file" >/dev/null
pass "Xbox controller remover keeps hyphenated canonical route"
jq -e '.commands[] | select(.binary == "omarchy-install-gaming-geforce-now" and .route == "omarchy install gaming geforce-now" and .filename_route == "omarchy install gaming geforce now" and (.routes | index("omarchy install gaming geforce now")))' "$commands_json_file" >/dev/null
pass "GeForce NOW installer keeps hyphenated canonical route"
jq -e '.commands[] | select(.binary == "omarchy-remove-gaming-geforce-now" and .route == "omarchy remove gaming geforce-now" and .filename_route == "omarchy remove gaming geforce now" and (.routes | index("omarchy remove gaming geforce now")))' "$commands_json_file" >/dev/null
pass "GeForce NOW remover keeps hyphenated canonical route"
jq -e '.commands[] | select(.binary == "omarchy-install-gaming-gpu-lib32" and .route == "omarchy install gaming gpu-lib32" and .filename_route == "omarchy install gaming gpu lib32" and (.routes | index("omarchy install gaming gpu lib32")))' "$commands_json_file" >/dev/null
pass "GPU lib32 installer keeps hyphenated canonical route"
assert_output_contains "hardware group help renders" "$output" "omarchy hw asus rog"
output=$("$CLI" hw asus)
assert_output_contains "partial hardware prefix renders matching commands" "$output" "omarchy hw asus rog"
assert_output_contains "partial hardware prefix includes nested match" "$output" "omarchy hw asus zenbook ux5406aa"
# beside a file that can't be a background.
ALLOW_CLI

declare -A CARRIED
CARRIED["shell/plugins/bar/Bar.qml"]='bar keyboard navigation: a focus ring over the bar icons'
CARRIED["shell/Ui/PanelKeyCatcher.qml"]='XF86Back handling: up one menu level, close at root'
CARRIED["shell/plugins/menu/MenuModel.js"]='menu search tolerates dictated punctuation and filler words; XF86Back handling; Fedora port: package guards resolve through pkg.py installed (fedoraPackageGuards); the upstream pacman snapshot is unchanged; omarchy-distro is a guard reader, read once for the menu distro gates'
CARRIED["bin/omarchy-launch-about"]='branding: the logo is measured on its text, not on its SGR escapes — without it the About window opens at the theme default and the sheen never builds'
CARRIED["bin/omarchy-cmd-default-browser"]='browser lookup reads the https handler when the http line names only omarchy-browser.desktop: the routing entry says where links go, not which browser opens them, so a list whose http handler is the router used to fall through to the Fedora firefox list and every web app died with "web apps need a Chromium-based browser"'
CARRIED["shell/plugins/panels/bluetooth/Model.js"]='Bluetooth panel: rename a device, show its friendly name, match either name'
CARRIED["shell/plugins/panels/bluetooth/Panel.qml"]='Bluetooth panel: rename a device, show its friendly name'
CARRIED["test/shell.d/bluetooth-test.sh"]='tests for the Bluetooth rename / friendly-name feature'

# Files Omedora replaces wholesale because upstream's version cannot run here.
# Exempt like CARRIED; unwind an entry when the reason goes away.
#  .github/workflows/test.yml: upstream (4.6) runs ./test/all inside its release
#  VM image on Namespace runners. Omedora's workflow of the same name runs the
#  L1 Fedora suite and the dual-distro CLI contract instead, and keeps the
#  file name so its run history and status badge stay continuous.
CARRIED[".github/workflows/test.yml"]='Omedora CI replaces upstream release-VM test workflow (needs omacom Namespace runners and release images)'

# Files the fork PRUNES: removed on purpose, so every upstream line shows as a
# deletion. Exempt because the whole file is gone, not because a deletion went
# unreviewed - this list IS the review. Kept explicit so one more dropped file
# still trips the audit.
PRUNED=(
  'bin/omarchy-games-retro-cores'
  'bin/omarchy-games-retro-install'
  'bin/omarchy-hw-asus-expertbook-b9406'
  'bin/omarchy-hw-asus-rog'
  'bin/omarchy-hw-asus-zenbook-ux5406aa'
  'bin/omarchy-hw-dell-xps-haptic-touchpad'
  'bin/omarchy-hw-dell-xps-oled'
  'bin/omarchy-hw-framework16'
  'bin/omarchy-hw-hybrid-gpu'
  'bin/omarchy-hw-intel-ptl'
  'bin/omarchy-hw-nvidia'
  'bin/omarchy-hw-nvidia-gsp'
  'bin/omarchy-hw-nvidia-without-gsp'
  'bin/omarchy-hw-recover-internal-monitor'
  'bin/omarchy-hw-surface'
  'bin/omarchy-install-ai-chatgpt'
  'bin/omarchy-install-ai-openclaw'
  'bin/omarchy-install-gaming-battlenet'
  'bin/omarchy-install-gaming-geforce-now'
  'bin/omarchy-install-gaming-gpu-lib32'
  'bin/omarchy-install-gaming-heroic'
  'bin/omarchy-install-gaming-lutris'
  'bin/omarchy-install-gaming-retroarch'
  'bin/omarchy-install-gaming-steam'
  'bin/omarchy-install-gaming-xbox-cloud'
  'bin/omarchy-install-gaming-xbox-controllers'
  'bin/omarchy-install-openclaw-cli'
  'bin/omarchy-install-service-1password'
  'bin/omarchy-install-service-dropbox'
  'bin/omarchy-install-service-nordvpn'
  'bin/omarchy-install-service-once'
  'bin/omarchy-install-service-signal'
  'bin/omarchy-install-service-sunshine'
  'bin/omarchy-install-service-tailscale'
  'bin/omarchy-launch-1password'
  'bin/omarchy-launch-battlenet'
  'bin/omarchy-launch-openclaw'
  'bin/omarchy-launch-signal'
  'bin/omarchy-launch-spotify'
  'bin/omarchy-openclaw-onboard'
  'bin/omarchy-remove-ai-openclaw'
  'bin/omarchy-remove-gaming-battlenet'
  'bin/omarchy-remove-gaming-geforce-now'
  'bin/omarchy-remove-gaming-heroic'
  'bin/omarchy-remove-gaming-lutris'
  'bin/omarchy-remove-gaming-minecraft'
  'bin/omarchy-remove-gaming-retroarch'
  'bin/omarchy-remove-gaming-steam'
  'bin/omarchy-remove-gaming-xbox-cloud'
  'bin/omarchy-remove-gaming-xbox-controllers'
  'bin/omarchy-remove-service-1password'
  'bin/omarchy-remove-service-dropbox'
  'bin/omarchy-remove-service-sunshine'
  'bin/omarchy-remove-service-tailscale'
  'default/applications/battlenet.desktop'
  'default/systemd/user/omarchy-recover-internal-monitor.service'
  'install/hardware/apple/fix-brcmfmac-supplicant.sh'
  'install/hardware/apple/fix-spi-keyboard.sh'
  'install/hardware/apple/fix-suspend-nvme.sh'
  'install/hardware/apple/fix-t2.sh'
  'install/hardware/asus-rog.sh'
  'install/hardware/asus/fix-asus-ptl-b9406-display.sh'
  'install/hardware/asus/fix-asus-ptl-b9406-touchpad.sh'
  'install/hardware/asus/fix-asus-ptl-display-backlight.sh'
  'install/hardware/asus/fix-z13-touchpad.sh'
  'install/hardware/dell-xps-touchpad-haptics.sh'
  'install/hardware/fix-surface-keyboard.sh'
  'install/hardware/framework/qmk-hid.sh'
  'install/hardware/framework16.sh'
  'install/hardware/intel/fred.sh'
  'install/hardware/lenovo/fix-yoga-pro7-bass-speakers.sh'
  'install/hardware/nvidia.sh'
  'install/hardware/surface.sh'
  'install/user/hardware/asus/fix-audio-mixer.sh'
  'install/user/hardware/asus/fix-mic.sh'
  'install/user/hardware/dell/xps13-text-scaling.sh'
  'install/user/hardware/framework/fix-f13-amd-audio-input.sh'
  'test/shell.d/xbox-controllers-install-test.sh'
  'test/shell.d/xbox-controllers-remove-test.sh'
)

is_pruned() {
  local f=$1 g
  for g in "${PRUNED[@]}"; do
    [[ $f == "$g" ]] && return 0
  done
  return 1
}

# Files kept but deliberately DIFFERENT in a way that removes upstream lines,
# grouped by divergence class. Globs allowed: the reason covers every match.
declare -A FORK_DIVERGENCE
FORK_DIVERGENCE["test/shell.d/hw-platform-test.sh"]="fork edit: this test contract changed with the port (distro token pin, pruned rows, 4.6 screensaver, inline skill descriptions)"
FORK_DIVERGENCE["test/shell.d/i18n-test.sh"]="fork edit: this test contract changed with the port (distro token pin, pruned rows, 4.6 screensaver, inline skill descriptions)"
FORK_DIVERGENCE["test/shell.d/menu-test.sh"]="fork edit: this test contract changed with the port (distro token pin, pruned rows, 4.6 screensaver, inline skill descriptions)"
FORK_DIVERGENCE["test/shell.d/pacman-templates-test.sh"]="fork edit: this test contract changed with the port (distro token pin, pruned rows, 4.6 screensaver, inline skill descriptions)"
FORK_DIVERGENCE["test/shell.d/pkg-drop-test.sh"]="fork edit: this test contract changed with the port (distro token pin, pruned rows, 4.6 screensaver, inline skill descriptions)"
FORK_DIVERGENCE["test/shell.d/platform-app-hooks-test.sh"]="fork edit: this test contract changed with the port (distro token pin, pruned rows, 4.6 screensaver, inline skill descriptions)"
FORK_DIVERGENCE["test/shell.d/provision-user-test.sh"]="fork edit: this test contract changed with the port (distro token pin, pruned rows, 4.6 screensaver, inline skill descriptions)"
FORK_DIVERGENCE["test/shell.d/theme-staging-test.sh"]="fork edit: this test contract changed with the port (distro token pin, pruned rows, 4.6 screensaver, inline skill descriptions)"
FORK_DIVERGENCE["default/i18n/*/cli.json"]="the 12 cli catalog keys of pruned features (gaming, services, nordvpn, openclaw) are dropped from every language"
FORK_DIVERGENCE["default/i18n/en/menu.json"]="the 35 menu catalog ids of the pruned rows are dropped; update.omarchy is relabelled Omedora"
FORK_DIVERGENCE["default/omarchy/omarchy-menu.jsonc"]="the 35 menu rows of pruned features are dropped (gaming, services, ChatGPT/OpenClaw desktop, hybrid-GPU and Dell-haptic hardware rows)"
FORK_DIVERGENCE["icon.txt"]="the fork ASCII banner replaces the upstream one"
FORK_DIVERGENCE[".greptile/files.json"]="two pruned installer paths dropped from the repo file list"
FORK_DIVERGENCE["bin/omarchy-default-agent"]="the OpenClaw arm is dropped (its installer is pruned)"
FORK_DIVERGENCE["bin/omarchy-reinstall-configs"]="the Arch path call to omarchy-refresh-limine is dropped (limine is pruned)"
FORK_DIVERGENCE["bin/omarchy-upgrade-to-quattro"]="the recover-internal-monitor unit enable call is dropped (unit pruned)"
FORK_DIVERGENCE["etc/fastfetch/config.jsonc"]="the fork OS and OS-Age lines (Fedora + Omedora branding); the rest of the panel is 4.6"
FORK_DIVERGENCE["install/hardware/all.sh"]="the run_logged lines of pruned hardware leaves"
FORK_DIVERGENCE["install/hardware/all-fedora.sh"]="the qmk-hid run_logged line of a pruned leaf"
FORK_DIVERGENCE["install/helpers/logging.sh"]="the logging cases of pruned hardware leaves"
FORK_DIVERGENCE["install/user/all.sh"]="the run_logged lines of pruned user hardware leaves"
FORK_DIVERGENCE["install/user/first-run/enable-user-units.sh"]="the pruned recover-internal-monitor unit"

fork_divergence() {
  local f=$1 k
  for k in "${!FORK_DIVERGENCE[@]}"; do
    if [[ $f == $k ]]; then
      printf '%s\n' "${FORK_DIVERGENCE[$k]}"
      return 0
    fi
  done
  return 1
}

modified_upstream=()
while IFS= read -r f; do
  [[ -n $f ]] || continue
  git cat-file -e "$PIN:$f" 2>/dev/null && modified_upstream+=("$f")
done < <(git diff --name-only "$PIN")

if (( ${#modified_upstream[@]} == 0 )); then
  fail "no modified upstream files found vs $PIN — the audit found nothing to check (bad pin?)"
fi
echo "# modified upstream files: ${#modified_upstream[@]}"

# For one file, return its deleted lines (diff '-' body lines, marker stripped).
deleted_lines() {
  git diff "$PIN" -- "$1" | sed -n 's/^-\([^-].*\)$/\1/p; s/^-$//p'
}

# Membership test: is $line in the (newline-separated) allowlist blob $2?
allowed() {
  local line="$1" blob="$2" entry
  # Compare line-by-line for an exact match (handles lines with special chars).
  while IFS= read -r entry; do
    [[ "$line" == "$entry" ]] && return 0
  done <<<"$blob"
  return 1
}

violations=0
for f in "${modified_upstream[@]}"; do
  if is_pruned "$f"; then
    pass "$f: pruned by the fork (the file is gone on purpose; see the PRUNED list)"
    continue
  fi
  if div=$(fork_divergence "$f"); then
    n=$(deleted_lines "$f" | grep -c . || true)
    pass "$f: fork divergence, $n upstream line(s) removed — $div"
    continue
  fi
  if [[ -n ${CARRIED[$f]:-} ]]; then
    n=$(deleted_lines "$f" | grep -c . || true)
    pass "$f: carried feature patch, $n deleted upstream line(s) — ${CARRIED[$f]}"
    continue
  fi
  blob="${ALLOW[$f]:-}"
  file_bad=0
  bad_lines=()
  while IFS= read -r dl; do
    # An empty deleted line (a removed blank line) is benign whitespace churn;
    # treat it as allowed implicitly.
    [[ -z $dl ]] && continue
    if ! allowed "$dl" "$blob"; then
      file_bad=1
      bad_lines+=("$dl")
    fi
  done < <(deleted_lines "$f")

  if (( file_bad )); then
    violations=$((violations + 1))
    printf '# UNALLOWED deletion(s) in %s:\n' "$f" >&2
    printf '#   - %s\n' "${bad_lines[@]}" >&2
    printf 'not ok - %s is additive-only (or allowlisted deletions)\n' "$f" >&2
  else
    if [[ -n $blob ]]; then
      pass "$f: deletions limited to the allowlisted relocations"
    else
      pass "$f: additive-only (no deleted lines)"
    fi
  fi
done

# Guard against allowlist rot: an ALLOW entry for a file that is no longer
# modified (or no longer deletes that line) is dead config — flag it so the table
# stays honest as relocations are unwound.
for f in "${!ALLOW[@]}"; do
  found=0
  for m in "${modified_upstream[@]}"; do [[ "$m" == "$f" ]] && found=1 && break; done
  if (( ! found )); then
    echo "# WARNING: allowlist has a stale entry (file no longer modified vs pin): $f" >&2
  fi
done
for f in "${!CARRIED[@]}"; do
  found=0
  for m in "${modified_upstream[@]}"; do [[ "$m" == "$f" ]] && found=1 && break; done
  if (( ! found )); then
    echo "# WARNING: CARRIED has a stale entry (file no longer modified vs pin — feature upstreamed?): $f" >&2
  fi
done

if (( violations > 0 )); then
  fail "byte-identity audit: $violations file(s) have undocumented upstream deletions"
fi

pass "byte-identity audit: all ${#modified_upstream[@]} modified upstream files are additive-only or allowlisted"
