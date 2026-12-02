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

ALLOW["bin/omarchy-provision-user"]='env -u BROWSER XDG_CURRENT_DESKTOP= xdg-settings set default-web-browser chromium.desktop
xdg-mime default HEY.desktop x-scheme-handler/mailto'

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

ALLOW["bin/omarchy-update"]='if [[ -z ${OMARCHY_UPDATE_LOGGED:-} ]]; then
trap '"'"'echo ""; echo -e "\033[0;31mSomething went wrong during the update!\n\nPlease review the output above carefully, correct the error, and retry the update.\n\nIf you need assistance, get help from the community at https://omarchy.org/discord\033[0m"'"'"' ERR'

# omarchy-update-confirm: the release-notes URL becomes a per-distro variable so
# Fedora links Omedora's releases; the Arch URL is unchanged.
ALLOW["bin/omarchy-update-confirm"]='  "$(omarchy-i18n update.whatsNew "https://github.com/omacom/omarchy/releases/latest")"'

# omarchy-update-restart: the kernel ownership probe goes through
# pkg_owns_file (pacman -Qo verbatim on Arch, rpm -qf on Fedora).
ALLOW["bin/omarchy-update-restart"]='    if [[ -f $kernel ]] && pacman -Qo "$kernel" &>/dev/null; then'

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
  exec setsid uwsm-app -- $browser_exec --app="$1" "${@:2}"'



# Two relocations in the menu data, combined under one key (a bash assoc array
# overwrites on a second assignment to the same key, so both deleted lines
# must share one value, newline-separated):
#  1. The Menu > Install > AUR entry gains a `when` distro gate so it hides on
#     Fedora (the AUR doesn't exist there). Editing the line deletes the
#     ungated upstream original. Unwind if the entry is dropped/repurposed.
#  2. The Menu > Update entry is rebranded Omarchy -> Omedora (user-facing
#     label). learn.omarchy keeps "Omarchy" (it is the actual Omarchy manual).
#     Unwind if the pin ever ships an Omedora-branded menu.
#  3. Menu > Install > AI > Claude Desktop (4.5) gains a `when` distro gate:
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
ALLOW["default/omarchy/omarchy-menu.jsonc"]='  "install.aur": {"icon":"󰣇","label":"AUR","action":"xdg-terminal-exec --app-id=org.omarchy.terminal omarchy-pkg-aur-install"},
  "update.omarchy": {"icon":"","iconFont":"omarchy","label":"Omarchy","action":"omarchy-launch-floating-terminal-with-presentation omarchy-update"},
  "install.ai.claude": {"icon":"","iconFont":"omarchy","label":"Claude Desktop","disabled":"omarchy-pkg-present claude-desktop","action":"omarchy-launch-floating-terminal-with-presentation omarchy-install-ai-claude"},
  "setup.default.dictation.superwhisper": {"icon":"","label":"Superwhisper","checked":"[[ \"$(omarchy-default-dictation)\" == \"superwhisper\" ]]","action":"omarchy-default-dictation superwhisper"},
  "install.browser.chrome": {"icon":"","label":"Chrome","disabled":"omarchy-pkg-present google-chrome","action":"omarchy-launch-floating-terminal-with-presentation '"'"'omarchy-install-browser chrome'"'"'"},
  "install.browser.edge": {"icon":"󰇩","label":"Edge","when":"omarchy-hw-x86","disabled":"omarchy-pkg-present microsoft-edge-stable-bin","action":"omarchy-launch-floating-terminal-with-presentation '"'"'omarchy-install-browser edge'"'"'"},
  "install.browser.brave": {"icon":"","label":"Brave","disabled":"omarchy-pkg-present brave-bin","action":"omarchy-launch-floating-terminal-with-presentation '"'"'omarchy-install-browser brave'"'"'"},
  "install.browser.brave-origin": {"icon":"","label":"Brave Origin","disabled":"omarchy-pkg-present brave-origin-bin","action":"omarchy-launch-floating-terminal-with-presentation '"'"'omarchy-install-browser brave-origin'"'"'"},
  "install.browser.zen": {"icon":"󰖟","label":"Zen","disabled":"omarchy-pkg-present zen-browser-bin","action":"omarchy-launch-floating-terminal-with-presentation '"'"'omarchy-install-browser zen'"'"'"},
  "install.service.1password": {"icon":"󰢁","label":"1Password","disabled":"omarchy-pkg-present 1password","action":"omarchy-launch-floating-terminal-with-presentation omarchy-install-service-1password"},
  "install.service.dropbox": {"icon":"","label":"Dropbox","when":"[[ $(getconf PAGESIZE) == 4096 ]]","disabled":"omarchy-pkg-present dropbox","action":"omarchy-launch-floating-terminal-with-presentation omarchy-install-service-dropbox"},
  "install.service.nordvpn": {"icon":"󱇱","label":"NordVPN","disabled":"omarchy-pkg-present nordvpn-bin","action":"omarchy-launch-floating-terminal-with-presentation omarchy-install-service-nordvpn"},
  "install.service.once": {"icon":"󰏖","label":"ONCE","disabled":"omarchy-pkg-present once-bin","action":"omarchy-launch-floating-terminal-with-presentation omarchy-install-service-once"},
  "install.service.notion": {"icon":"","label":"Notion","disabled":"omarchy-pkg-present notion-desktop","action":"omarchy-install-and-launch Notion notion-desktop com.notion.app.desktop.notion"},
  "install.editor.vscode": {"icon":"","label":"VSCode","disabled":"omarchy-pkg-present visual-studio-code-bin","action":"omarchy-launch-floating-terminal-with-presentation omarchy-install-editor-vscode"},
  "install.editor.cursor": {"icon":"","iconFont":"omarchy","label":"Cursor","disabled":"omarchy-pkg-present cursor-bin","action":"omarchy-install-and-launch Cursor cursor-bin cursor"},
  "install.editor.zed": {"icon":"","label":"Zed","disabled":"omarchy-pkg-present zed","action":"omarchy-launch-floating-terminal-with-presentation omarchy-install-editor-zed"},
  "install.editor.sublime": {"icon":"","label":"Sublime Text","disabled":"omarchy-pkg-present sublime-text-4","action":"omarchy-install-and-launch '"'"'Sublime Text'"'"' sublime-text-4 sublime_text"},
  "install.editor.emacs": {"icon":"","label":"Emacs","disabled":"omarchy-pkg-present omarchy-emacs","action":"omarchy-launch-floating-terminal-with-presentation omarchy-install-editor-emacs"},
  "install.ai.chatgpt": {"icon":"","iconFont":"omarchy","label":"ChatGPT Desktop","disabled":"omarchy-pkg-present openai-codex-desktop","action":"omarchy-launch-floating-terminal-with-presentation omarchy-install-ai-chatgpt"},
  "install.ai.amp": {"icon":"","iconFont":"omarchy","label":"Amp Desktop","disabled":"omarchy-pkg-present amp-desktop-bin","action":"omarchy-install-and-launch '"'"'Amp Desktop'"'"' amp-desktop-bin amp-desktop"},
  "install.ai.grok-bot": {"icon":"","iconFont":"omarchy","label":"Grok Bot","disabled":"omarchy-pkg-present grok-bot","action":"omarchy-install-and-launch '"'"'Grok Bot'"'"' grok-bot grok-bot"},
  "install.ai.hermes": {"icon":"","iconFont":"omarchy","label":"Hermes Desktop","disabled":"omarchy-pkg-present hermes-desktop","action":"omarchy-launch-floating-terminal-with-presentation omarchy-install-ai-hermes"},
  "install.ai.lm-studio": {"icon":"","iconFont":"omarchy","label":"LM Studio","disabled":"omarchy-pkg-present lmstudio-bin","action":"omarchy-install-app '"'"'LM Studio'"'"' lmstudio-bin"},
  "install.ai.perplexity": {"icon":"","iconFont":"omarchy","label":"Perplexity","disabled":"omarchy-pkg-present perplexity","action":"omarchy-install-and-launch Perplexity perplexity perplexity"},
  "install.gaming.xbox-controllers": {"icon":"󰂯","label":"Xbox Controllers","disabled":"omarchy-pkg-present xpadneo-dkms","action":"omarchy-launch-floating-terminal-with-presentation omarchy-install-gaming-xbox-controllers"},
  "install.gaming.battlenet": {"icon":"","label":"Battle.net","when":"omarchy-hw-x86","disabled":"[[ -d $HOME/Games/battlenet ]]","action":"omarchy-launch-floating-terminal-with-presentation omarchy-install-gaming-battlenet"},
  "install.development.php.symfony": {"icon":"","label":"Symfony","disabled":"omarchy-pkg-present symfony-cli","action":"omarchy-launch-floating-terminal-with-presentation '"'"'omarchy-install-dev-env symfony'"'"'"},
  "setup.default.agent.hermes": {"icon":"","iconFont":"omarchy","label":"Hermes","checked":"[[ \"$(omarchy-default-agent)\" == \"hermes\" ]]","action":"omarchy-default-agent hermes"},
  "setup.default.browser.chrome": {"icon":"󰊯","label":"Chrome","checked":"[[ \"$(omarchy-default-browser)\" == \"chrome\" ]]","action":"omarchy-default-browser chrome"},
  "setup.default.browser.edge": {"icon":"󰇩","label":"Edge","checked":"[[ \"$(omarchy-default-browser)\" == \"edge\" ]]","action":"omarchy-default-browser edge"},
  "setup.default.browser.brave": {"icon":"󰖟","label":"Brave","checked":"[[ \"$(omarchy-default-browser)\" == \"brave\" ]]","action":"omarchy-default-browser brave"},
  "setup.default.browser.brave-origin": {"icon":"󰖟","label":"Brave Origin","checked":"[[ \"$(omarchy-default-browser)\" == \"brave-origin\" ]]","action":"omarchy-default-browser brave-origin"},
  "setup.default.browser.zen": {"icon":"󰖟","label":"Zen","checked":"[[ \"$(omarchy-default-browser)\" == \"zen\" ]]","action":"omarchy-default-browser zen"},
  "setup.default.editor.vscode": {"icon":"","label":"VSCode","checked":"[[ \"$(omarchy-default-editor)\" == \"code\" ]]","action":"omarchy-default-editor code"},
  "setup.default.editor.cursor": {"icon":"","iconFont":"omarchy","label":"Cursor","checked":"[[ \"$(omarchy-default-editor)\" == \"cursor\" ]]","action":"omarchy-default-editor cursor"},
  "setup.default.editor.zed": {"icon":"","label":"Zed","checked":"[[ \"$(omarchy-default-editor)\" == \"zeditor\" ]]","action":"omarchy-default-editor zed"},
  "setup.default.editor.sublime": {"icon":"","label":"Sublime Text","checked":"[[ \"$(omarchy-default-editor)\" == \"subl\" ]]","action":"omarchy-default-editor sublime_text"},
  "setup.default.editor.emacs": {"icon":" ","label":"Emacs","checked":"[[ \"$(omarchy-default-editor)\" == \"emacs\" ]]","action":"omarchy-default-editor emacs"},
  "install.style.font.meslo": {"icon":"","label":"Meslo LG Mono","action":"omarchy-install-font '"'"'Meslo LG Mono'"'"' ttf-meslo-nerd '"'"'MesloLGL Nerd Font'"'"'"},
  "install.style.font.fira": {"icon":"","label":"Fira Code","action":"omarchy-install-font '"'"'Fira Code'"'"' ttf-firacode-nerd '"'"'FiraCode Nerd Font'"'"'"},
  "install.style.font.victor": {"icon":"","label":"Victor Code","action":"omarchy-install-font '"'"'Victor Code'"'"' ttf-victor-mono-nerd '"'"'VictorMono Nerd Font'"'"'"},
  "install.style.font.bitstream": {"icon":"","label":"Bitstream Vera Mono","action":"omarchy-install-font '"'"'Bitstream Vera Code'"'"' ttf-bitstream-vera-mono-nerd '"'"'BitstromWera Nerd Font'"'"'"},
  "install.style.font.iosevka": {"icon":"","label":"Iosevka","action":"omarchy-install-font Iosevka ttf-iosevka-nerd '"'"'Iosevka Nerd Font Mono'"'"'"},
  "install.development.docker-dbs": {"icon":"","label":"Docker DB","action":"omarchy-launch-floating-terminal-with-presentation omarchy-install-docker-dbs"},
  "setup.default.browser.chromium": {"icon":"","label":"Chromium","checked":"[[ \"$(omarchy-default-browser)\" == \"chromium\" ]]","action":"omarchy-default-browser chromium"},
  "setup.default.browser.chrome": {"icon":"󰊯","label":"Chrome","when":"[[ \"$(omarchy-distro)\" != \"fedora\" ]] || omarchy-cmd-present google-chrome-stable","checked":"[[ \"$(omarchy-default-browser)\" == \"chrome\" ]]","action":"omarchy-default-browser chrome"},
  "setup.default.browser.brave": {"icon":"󰖟","label":"Brave","when":"[[ \"$(omarchy-distro)\" != \"fedora\" ]] || omarchy-cmd-present brave","checked":"[[ \"$(omarchy-default-browser)\" == \"brave\" ]]","action":"omarchy-default-browser brave"},
  "setup.default.browser.edge": {"icon":"󰇩","label":"Edge","when":"[[ \"$(omarchy-distro)\" != \"fedora\" ]] || omarchy-cmd-present microsoft-edge-stable","checked":"[[ \"$(omarchy-default-browser)\" == \"edge\" ]]","action":"omarchy-default-browser edge"},
  "setup.default.browser.zen": {"icon":"󰖟","label":"Zen","when":"[[ \"$(omarchy-distro)\" != \"fedora\" ]] || omarchy-cmd-present zen-browser","checked":"[[ \"$(omarchy-default-browser)\" == \"zen\" ]]","action":"omarchy-default-browser zen"},
  "setup.default.dictation.superwhisper": {"icon":"","label":"Superwhisper","when":"[[ \"$(omarchy-distro)\" != \"fedora\" ]]","checked":"[[ \"$(omarchy-default-dictation)\" == \"superwhisper\" ]]","action":"omarchy-default-dictation superwhisper"},
  "setup.default.dictation.voxtype": {"icon":"","label":"Voxtype","checked":"[[ \"$(omarchy-default-dictation)\" == \"voxtype\" ]]","action":"omarchy-default-dictation voxtype"},
  "setup.default.terminal.alacritty": {"icon":"","label":"Alacritty","checked":"[[ \"$(omarchy-default-terminal)\" == \"alacritty\" ]]","action":"omarchy-default-terminal alacritty"},
  "setup.default.terminal.ghostty": {"icon":"","label":"Ghostty","checked":"[[ \"$(omarchy-default-terminal)\" == \"ghostty\" ]]","action":"omarchy-default-terminal ghostty"},
  "setup.default.terminal.kitty": {"icon":"","label":"Kitty","checked":"[[ \"$(omarchy-default-terminal)\" == \"kitty\" ]]","action":"omarchy-default-terminal kitty"},
  "setup.default.editor.vscode": {"icon":"","label":"VSCode","when":"[[ \"$(omarchy-distro)\" != \"fedora\" ]] || omarchy-cmd-present code","checked":"[[ \"$(omarchy-default-editor)\" == \"code\" ]]","action":"omarchy-default-editor code"},
  "setup.default.editor.cursor": {"icon":"","iconFont":"omarchy","label":"Cursor","when":"[[ \"$(omarchy-distro)\" != \"fedora\" ]] || omarchy-cmd-present cursor","checked":"[[ \"$(omarchy-default-editor)\" == \"cursor\" ]]","action":"omarchy-default-editor cursor"},
  "setup.default.editor.zed": {"icon":"","label":"Zed","when":"[[ \"$(omarchy-distro)\" != \"fedora\" ]] || omarchy-cmd-present zeditor","checked":"[[ \"$(omarchy-default-editor)\" == \"zeditor\" ]]","action":"omarchy-default-editor zed"},
  "setup.default.editor.sublime": {"icon":"","label":"Sublime Text","when":"[[ \"$(omarchy-distro)\" != \"fedora\" ]] || omarchy-cmd-present subl","checked":"[[ \"$(omarchy-default-editor)\" == \"subl\" ]]","action":"omarchy-default-editor sublime_text"},
  "setup.default.editor.helix": {"icon":"","label":"Helix","checked":"[[ \"$(omarchy-default-editor)\" == \"helix\" ]]","action":"omarchy-default-editor helix"},
  "install.package": {"icon":"󰣇","label":"Package","action":"xdg-terminal-exec --app-id=org.omarchy.terminal omarchy-pkg-install"},
  "install.style.font.meslo": {"icon":"","label":"Meslo LG Mono","when":"[[ \"$(omarchy-distro)\" != \"fedora\" ]]","action":"omarchy-install-font '"'"'Meslo LG Mono'"'"' ttf-meslo-nerd '"'"'MesloLGL Nerd Font'"'"'"},
  "install.style.font.fira": {"icon":"","label":"Fira Code","when":"[[ \"$(omarchy-distro)\" != \"fedora\" ]]","action":"omarchy-install-font '"'"'Fira Code'"'"' ttf-firacode-nerd '"'"'FiraCode Nerd Font'"'"'"},
  "install.style.font.victor": {"icon":"","label":"Victor Code","when":"[[ \"$(omarchy-distro)\" != \"fedora\" ]]","action":"omarchy-install-font '"'"'Victor Code'"'"' ttf-victor-mono-nerd '"'"'VictorMono Nerd Font'"'"'"},
  "install.style.font.bitstream": {"icon":"","label":"Bitstream Vera Mono","when":"[[ \"$(omarchy-distro)\" != \"fedora\" ]]","action":"omarchy-install-font '"'"'Bitstream Vera Code'"'"' ttf-bitstream-vera-mono-nerd '"'"'BitstromWera Nerd Font'"'"'"},
  "install.style.font.iosevka": {"icon":"","label":"Iosevka","when":"[[ \"$(omarchy-distro)\" != \"fedora\" ]]","action":"omarchy-install-font Iosevka ttf-iosevka-nerd '"'"'Iosevka Nerd Font Mono'"'"'"},
  "install.aur": {"icon":"󰣇","label":"AUR","when":"[[ \"$(omarchy-distro)\" != \"fedora\" ]]","action":"xdg-terminal-exec --app-id=org.omarchy.terminal omarchy-pkg-aur-install"},
  "install.preinstalls": {"icon":"󰏓","label":"Preinstalls","disabled":"[[ ! -f $HOME/.local/state/omarchy/preinstalls-removed ]]","action":"omarchy-launch-floating-terminal-with-presentation omarchy-install-preinstalls"},
  "install.browser.chrome": {"icon":"","label":"Chrome","when":"[[ \"$(omarchy-distro)\" != \"fedora\" ]]","disabled":"omarchy-pkg-present google-chrome","action":"omarchy-launch-floating-terminal-with-presentation '"'"'omarchy-install-browser chrome'"'"'"},
  "install.browser.edge": {"icon":"󰇩","label":"Edge","when":"omarchy-hw-x86 && [[ \"$(omarchy-distro)\" != \"fedora\" ]]","disabled":"omarchy-pkg-present microsoft-edge-stable-bin","action":"omarchy-launch-floating-terminal-with-presentation '"'"'omarchy-install-browser edge'"'"'"},
  "install.browser.brave": {"icon":"","label":"Brave","when":"[[ \"$(omarchy-distro)\" != \"fedora\" ]]","disabled":"omarchy-pkg-present brave-bin","action":"omarchy-launch-floating-terminal-with-presentation '"'"'omarchy-install-browser brave'"'"'"},
  "install.browser.brave-origin": {"icon":"","label":"Brave Origin","when":"[[ \"$(omarchy-distro)\" != \"fedora\" ]]","disabled":"omarchy-pkg-present brave-origin-bin","action":"omarchy-launch-floating-terminal-with-presentation '"'"'omarchy-install-browser brave-origin'"'"'"},
  "install.browser.zen": {"icon":"󰖟","label":"Zen","when":"[[ \"$(omarchy-distro)\" != \"fedora\" ]]","disabled":"omarchy-pkg-present zen-browser-bin","action":"omarchy-launch-floating-terminal-with-presentation '"'"'omarchy-install-browser zen'"'"'"},
  "install.editor.vscode": {"icon":"","label":"VSCode","when":"[[ \"$(omarchy-distro)\" != \"fedora\" ]]","disabled":"omarchy-pkg-present visual-studio-code-bin","action":"omarchy-launch-floating-terminal-with-presentation omarchy-install-editor-vscode"},
  "install.editor.cursor": {"icon":"","iconFont":"omarchy","label":"Cursor","when":"[[ \"$(omarchy-distro)\" != \"fedora\" ]]","disabled":"omarchy-pkg-present cursor-bin","action":"omarchy-install-and-launch Cursor cursor-bin cursor"},
  "install.editor.zed": {"icon":"","label":"Zed","when":"[[ \"$(omarchy-distro)\" != \"fedora\" ]]","disabled":"omarchy-pkg-present zed","action":"omarchy-launch-floating-terminal-with-presentation omarchy-install-editor-zed"},
  "install.editor.sublime": {"icon":"","label":"Sublime Text","when":"[[ \"$(omarchy-distro)\" != \"fedora\" ]]","disabled":"omarchy-pkg-present sublime-text-4","action":"omarchy-install-and-launch '"'"'Sublime Text'"'"' sublime-text-4 sublime_text"},
  "install.editor.helix": {"icon":"","label":"Helix","disabled":"omarchy-pkg-present helix","action":"omarchy-launch-floating-terminal-with-presentation omarchy-install-editor-helix"},
  "install.editor.emacs": {"icon":"","label":"Emacs","when":"[[ \"$(omarchy-distro)\" != \"fedora\" ]]","disabled":"omarchy-pkg-present omarchy-emacs","action":"omarchy-launch-floating-terminal-with-presentation omarchy-install-editor-emacs"},
  "install.ai.amp": {"icon":"","iconFont":"omarchy","label":"Amp Desktop","when":"[[ \"$(omarchy-distro)\" != \"fedora\" ]]","disabled":"omarchy-pkg-present amp-desktop-bin","action":"omarchy-install-and-launch '"'"'Amp Desktop'"'"' amp-desktop-bin amp-desktop"},
  "install.ai.claude": {"icon":"","iconFont":"omarchy","label":"Claude Desktop","when":"[[ \"$(omarchy-distro)\" != \"fedora\" ]]","disabled":"omarchy-pkg-present claude-desktop","action":"omarchy-launch-floating-terminal-with-presentation omarchy-install-ai-claude"},
  "install.ai.grok-bot": {"icon":"","iconFont":"omarchy","label":"Grok Bot","when":"[[ \"$(omarchy-distro)\" != \"fedora\" ]]","disabled":"omarchy-pkg-present grok-bot","action":"omarchy-install-and-launch '"'"'Grok Bot'"'"' grok-bot grok-bot"},
  "install.ai.lm-studio": {"icon":"","iconFont":"omarchy","label":"LM Studio","when":"[[ \"$(omarchy-distro)\" != \"fedora\" ]]","disabled":"omarchy-pkg-present lmstudio-bin","action":"omarchy-install-app '"'"'LM Studio'"'"' lmstudio-bin"},
  "install.ai.ollama": {"icon":"","iconFont":"omarchy","label":"Ollama","disabled":"omarchy-cmd-present ollama","action":"if omarchy-cmd-present nvidia-smi; then ollama_pkg=ollama-cuda; elif omarchy-cmd-present rocminfo; then ollama_pkg=ollama-rocm; else ollama_pkg=ollama; fi; omarchy-install-app Ollama \"$ollama_pkg\""},
  "install.ai.perplexity": {"icon":"","iconFont":"omarchy","label":"Perplexity","when":"[[ \"$(omarchy-distro)\" != \"fedora\" ]]","disabled":"omarchy-pkg-present perplexity","action":"omarchy-install-and-launch Perplexity perplexity perplexity"},
  "install.development.php.symfony": {"icon":"","label":"Symfony","when":"[[ \"$(omarchy-distro)\" != \"fedora\" ]]","disabled":"omarchy-pkg-present symfony-cli","action":"omarchy-launch-floating-terminal-with-presentation '"'"'omarchy-install-dev-env symfony'"'"'"},
  "remove.package": {"icon":"󰣇","label":"Package","action":"xdg-terminal-exec --app-id=org.omarchy.terminal omarchy-pkg-remove"},
  "setup.default.editor.emacs": {"icon":" ","label":"Emacs","when":"[[ \"$(omarchy-distro)\" != \"fedora\" ]] || omarchy-cmd-present emacs","checked":"[[ \"$(omarchy-default-editor)\" == \"emacs\" ]]","action":"omarchy-default-editor emacs"},'
# default/agents/skills/omarchy/SKILL.md: the shipped agent skill sent Fedora users
# (mutable and bootc alike) to pacman/AUR for package installs, promised a writable
# /usr, and reset configs with a bare `omarchy reinstall` — all false or dead ends on
# the Fedora port, where `omarchy pkg add <rpm>` exits 1 asking for an image bake and
# the reinstall group ships only `configs`. The Arch-only lines are REPLACED in place
# by distro-aware text (`omarchy-distro` table + the Fedora paragraphs) instead of
# being qualified in an appended section: this skill is read in pieces, so a
# contradiction left in the middle ("| **Arch Linux** | Base OS |", the AUR fallback
# in the decision framework) is worse than the audit churn. Lines below are the exact
# upstream texts the Fedora text replaces. Unwind when the pin's skill is itself
# distro-aware.
ALLOW["default/agents/skills/omarchy/SKILL.md"]='Manage [Omarchy](https://omarchy.org/) Linux systems - a beautiful, fun, agentic Arch Linux distribution with Hyprland.
This directory is owned by the omarchy package. Any local changes will be
overwritten on the next `omarchy update`.
privileged work. Omarchy may grant passwordless `sudo` access to particular
| **Arch Linux** | Base OS | `/etc/`, `~/.config/` |
omarchy update                  # Full system update
omarchy reinstall
5. **Is it a package install?** Use `omarchy pkg add <pkgs...>` (or `omarchy pkg aur add <pkgs...>` for AUR-only packages)'

# bin/omarchy-system-{logout,reboot,shutdown}: upstream 4.5 retired these and
# moved the behaviour into bin/omarchy-system, whose metadata declares the
# `omarchy logout|reboot|shutdown` aliases. The fork keeps the bins — six files
# call omarchy-system-reboot by binary name, including bin/omarchy-ostree/update
# — but they must not ALSO claim those aliases: two owners per route fails
# `omarchy commands --check`, which upstream's test/cli runs over the tree.
ALLOW["bin/omarchy-system-logout"]='# omarchy:aliases=omarchy logout'
ALLOW["bin/omarchy-system-reboot"]='# omarchy:aliases=omarchy reboot'
ALLOW["bin/omarchy-system-shutdown"]='# omarchy:aliases=omarchy shutdown'

# bin/omarchy-theme-set-gnome: the dark-theme line moves one level deeper under a
# distro branch. "Adwaita-dark" is not a resolvable GTK theme NAME for GTK 3.24
# (it derives the variant itself, looks for "Adwaita-dark-dark", misses, and
# silently renders light Adwaita), so Fedora sets the resolvable name and carries
# the dark VARIANT in the GTK settings files, which is the only route available
# where no XSETTINGS daemon runs; Arch keeps the upstream line verbatim.
ALLOW["bin/omarchy-theme-set-gnome"]='  gsettings set org.gnome.desktop.interface gtk-theme "Adwaita-dark"'

# test/cli: the Arch contract suite upstream ships asserts on command families
# the port pruned (gaming xbox-cloud/controllers/geforce-now/gpu-lib32, the dev
# benchmark CLI, and omarchy-refresh-pacman's sudo metadata). Each assertion named
# a binary or route that no longer exists, so the container suite aborted (jq -e
# with no match exits 4) before testing anything else. The three PROPERTIES they
# guarded are re-asserted on commands the port keeps: hidden commands appear in
# `--all` and not in the default listing, a hyphenated canonical route keeps its
# spaced filename route (dev-env, theme bg-switcher), and requires_sudo is still
# exposed (omarchy-debug). The value below holds the exact upstream texts removed;
# embedded single quotes are escaped as '"'"' for the single-quoted bash value.
# test/cli: the Arch contract suite upstream ships asserts on command families
# the port pruned — gaming (xbox-cloud/controllers/geforce-now/gpu-lib32), the
# dev benchmark CLI, omarchy-refresh-pacman's sudo metadata, and the `hw asus`
# partial prefix. A binary or route that no longer exists made `jq -e` find no
# match (exit 4) and the container suite aborted before testing anything else.
# The properties they guarded are re-asserted on survivors: hidden commands in
# `--all` and not in the default listing, hyphenated canonical routes (dev-env,
# theme bg-switcher), requires_sudo (omarchy-debug), and the hw group help
# listing a surviving child route (hw intel sof). Value = exact upstream texts
# removed; embedded single quotes escaped as '"'"' for the bash single-quoted value.
# test/cli: the Arch contract suite upstream ships asserts on command families
# the port pruned — gaming (xbox-cloud/controllers/geforce-now/gpu-lib32), the
# dev benchmark CLI, the dev theme-preview renderer, omarchy-refresh-pacman's sudo
# metadata, and the `hw asus` partial prefix. A binary or route that no longer
# exists made `jq -e` find no match (exit 4) or the shell report 127, and the
# container suite aborted before testing anything else. The properties they
# guarded are re-asserted on survivors: hidden commands in `--all` and not in the
# default listing, hyphenated canonical routes (dev-env, theme bg-switcher),
# requires_sudo (omarchy-debug), and the hw group help listing a surviving child
# route (hw intel sof). Value = exact upstream texts removed; embedded single
# quotes escaped as '"'"' for the bash single-quoted value.
ALLOW["test/cli"]='"$CLI" commands --all --json | jq -e '"'"'.commands[] | select(.route == "omarchy dev benchmark cli")'"'"' >/dev/null
pass "benchmark command is discoverable in all commands"
"$CLI" commands --json | jq -e '"'"'.commands[] | select(.binary == "omarchy-install-gaming-xbox-cloud" and .route == "omarchy install gaming xbox-cloud" and .filename_route == "omarchy install gaming xbox cloud" and (.routes | index("omarchy install gaming xbox cloud")))'"'"' >/dev/null
pass "Xbox Cloud installer keeps hyphenated canonical route"

"$CLI" commands --json | jq -e '"'"'.commands[] | select(.binary == "omarchy-install-gaming-xbox-controllers" and .route == "omarchy install gaming xbox-controllers" and .filename_route == "omarchy install gaming xbox controllers" and (.routes | index("omarchy install gaming xbox controllers")))'"'"' >/dev/null
pass "Xbox controller installer keeps hyphenated canonical route"

"$CLI" commands --json | jq -e '"'"'.commands[] | select(.binary == "omarchy-remove-gaming-xbox-controllers" and .route == "omarchy remove gaming xbox-controllers" and .filename_route == "omarchy remove gaming xbox controllers" and (.routes | index("omarchy remove gaming xbox controllers")))'"'"' >/dev/null
pass "Xbox controller remover keeps hyphenated canonical route"
"$CLI" commands --json | jq -e '"'"'.commands[] | select(.binary == "omarchy-install-gaming-geforce-now" and .route == "omarchy install gaming geforce-now" and .filename_route == "omarchy install gaming geforce now" and (.routes | index("omarchy install gaming geforce now")))'"'"' >/dev/null
pass "GeForce NOW installer keeps hyphenated canonical route"
"$CLI" commands --json | jq -e '"'"'.commands[] | select(.binary == "omarchy-remove-gaming-geforce-now" and .route == "omarchy remove gaming geforce-now" and .filename_route == "omarchy remove gaming geforce now" and (.routes | index("omarchy remove gaming geforce now")))'"'"' >/dev/null
pass "GeForce NOW remover keeps hyphenated canonical route"

"$CLI" commands --json | jq -e '"'"'.commands[] | select(.binary == "omarchy-install-gaming-gpu-lib32" and .route == "omarchy install gaming gpu-lib32" and .filename_route == "omarchy install gaming gpu lib32" and (.routes | index("omarchy install gaming gpu lib32")))'"'"' >/dev/null
pass "GPU lib32 installer keeps hyphenated canonical route"

"$CLI" commands --json | jq -e '"'"'.commands[] | select(.binary == "omarchy-refresh-pacman" and .requires_sudo == true)'"'"' >/dev/null
assert_output_contains "hardware group help renders" "$output" "omarchy hw asus rog"
output=$("$CLI" hw asus)
assert_output_contains "partial hardware prefix renders matching commands" "$output" "omarchy hw asus rog"
assert_output_contains "partial hardware prefix includes nested match" "$output" "omarchy hw asus zenbook ux5406aa"
output=$("$CLI" dev benchmark cli --repeat=1)
assert_output_contains "benchmark command runs" "$output" "Omarchy CLI benchmark"
preview_output=$(OMARCHY_PATH="$ROOT" HOME="$PI_TMPDIR" "$ROOT/bin/omarchy-dev-theme-preview" "$NEXT_THEME/colors.toml" --no-color)
assert_output_contains "theme preview shows background to bright_foreground gradient" "$preview_output" "background -> bright_foreground gradient"
assert_output_contains "theme preview orders light mode ramp light to dark" "$preview_output" "Neutral ramp (lightest -> darkest)"
assert_output_contains "theme preview includes dark background slots" "$preview_output" "darker_background"
assert_output_contains "theme preview shows selected text sample" "$preview_output" "This is some [selected text] in a sentence"
assert_output_contains "theme preview shows practical terminal samples" "$preview_output" "Terminal/UI samples"
assert_output_contains "theme preview shows ANSI palette strips" "$preview_output" "ANSI palette strips"'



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
declare -A CARRIED
CARRIED["shell/plugins/bar/Bar.qml"]='bar keyboard navigation: a focus ring over the bar icons'
CARRIED["shell/Ui/PanelKeyCatcher.qml"]='XF86Back handling: up one menu level, close at root'
CARRIED["shell/plugins/menu/MenuModel.js"]='menu search tolerates dictated punctuation and filler words; XF86Back handling; Fedora port: package guards resolve through pkg.py installed and omarchy-pkg-installable through the helper for the host kind (fedoraPackageGuards, mutable and immutable both); the upstream pacman snapshot is unchanged; omarchy-distro is a guard reader, read once for the menu distro gates'
CARRIED["shell/plugins/panels/bluetooth/Model.js"]='Bluetooth panel: rename a device, show its friendly name, match either name'
CARRIED["shell/plugins/panels/bluetooth/Panel.qml"]='Bluetooth panel: rename a device, show its friendly name'
CARRIED["test/shell.d/bluetooth-test.sh"]='tests for the Bluetooth rename / friendly-name feature'
CARRIED["bin/omarchy-launch-about"]='the logo is measured on the text rather than the bytes: logo_dimensions and logo_landmark strip the art SGR runs first, so a branded logo sizes the window for the cells it draws and is still found in the render fastfetch drew (measured raw, the width is the escapes own and the landmark is a line never on screen, which leaves the window at the theme default and the sheen unbuilt)'
CARRIED["test/shell.d/launch-about-test.sh"]='tests for measuring a coloured logo: the width is its cells, the landmark its longest line without escapes'
CARRIED["bin/omarchy-branding-about-animation"]='the About sheen animates a logo that carries its own colour: a row is split into its SGR runs, only the cells the band covers are repainted white, and a run the band cuts through is given its colour back. A logo with no colour of its own takes upstream''s slice byte for byte, and everything upstream refused (wide glyphs, tabs, placeholders, escapes it cannot measure) is still refused'
CARRIED["test/shell.d/branding-about-animation-test.sh"]='tests for the coloured-logo sheen: the escape-refusal case became an animation case, plus per-cell colour and glyph invariants across every frame'

# .github/workflows/i18n-sync.yml is upstream's daily translation sync, and it is
# hardcoded to a `quattro` branch: the checkout ref, the PR base, and the push
# trigger. Neither this fork nor upstream has that branch (upstream's omedora-4
# carries the same stale refs, so its own scheduled run fails identically), and
# the job additionally needs MUSE_API_KEY and I18N_SYNC_TOKEN, which this repo
# does not carry — so it can never succeed here; it only added a red run a day,
# which trains everyone to ignore red. Translations arrive with each upstream
# rebase, and i18n-check.yml still guards catalog consistency on PRs. Restore it
# from upstream (adding the two secrets first) if the fork should ever translate
# on its own.
CARRIED[".github/workflows/i18n-sync.yml"]='upstream'\''s daily translation sync, hardcoded to a quattro branch neither repo has, and needing two secrets this repo does not carry'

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
