#!/bin/bash
# One-time setup for working on The Source website with Claude (Mac).
# Safe to run again at any time: it skips what's already done.
#
# It needs no administrator password. It:
#   1. installs Apple's developer tools (git + Python) if missing, after you click Install
#   2. installs GitHub's command-line tool "gh" into your home folder
#   3. signs you into GitHub in your browser
#   4. downloads the website to ~/sourcewebsite (or updates it)
#   5. optionally connects to the NAS share with the dashboard data (for updating impact numbers)
#   6. checks the Claude app is installed
set -euo pipefail

REPO="i-am-the-source/sourcewebsite"
DEST="${SOURCEWEBSITE_DIR:-$HOME/sourcewebsite}"
BIN="$HOME/.local/bin"

bold() { printf '\n\033[1m%s\033[0m\n' "$*"; }
ok()   { printf '  ✓ %s\n' "$*"; }
note() { printf '  %s\n' "$*"; }

bold "Setting up The Source website on this Mac"

# 1. git + Python (Apple Command Line Tools)
bold "1/6  Developer tools (git, Python)"
if xcode-select -p >/dev/null 2>&1 && command -v git >/dev/null && command -v python3 >/dev/null; then
  ok "already installed"
else
  xcode-select --install >/dev/null 2>&1 || true
  note "A window has opened: click \"Install\" and accept. This can take 5–15 minutes."
  note "Waiting for it to finish…"
  for _ in $(seq 1 180); do
    xcode-select -p >/dev/null 2>&1 && git --version >/dev/null 2>&1 && break
    sleep 10
  done
  xcode-select -p >/dev/null 2>&1 || { echo "The developer tools didn't finish installing. Run this setup again once they have."; exit 1; }
  ok "installed"
fi

# 2. GitHub CLI, into ~/.local/bin (no admin needed)
bold "2/6  GitHub tool (gh)"
export PATH="$BIN:$PATH"
if command -v gh >/dev/null 2>&1; then
  ok "already installed ($(gh --version | head -1))"
else
  mkdir -p "$BIN" "$HOME/.local/share"
  ARCH=$(uname -m); [ "$ARCH" = "x86_64" ] && ARCH=amd64
  URL=$(curl -fsSL https://api.github.com/repos/cli/cli/releases/latest \
        | grep -o "https://[^\"]*macOS_${ARCH}\.zip" | head -1)
  [ -n "$URL" ] || URL=$(curl -fsSL https://api.github.com/repos/cli/cli/releases/latest \
        | grep -o 'https://[^"]*macOS_universal\.zip' | head -1)
  [ -n "$URL" ] || { echo "Couldn't find the GitHub tool to download. Check the internet connection and try again."; exit 1; }
  TMP=$(mktemp -d)
  curl -fsSL "$URL" -o "$TMP/gh.zip"
  unzip -q "$TMP/gh.zip" -d "$TMP"
  rm -rf "$HOME/.local/share/gh-cli"
  mv "$TMP"/gh_*_macOS_* "$HOME/.local/share/gh-cli"
  ln -sf "$HOME/.local/share/gh-cli/bin/gh" "$BIN/gh"
  rm -rf "$TMP"
  grep -qs '.local/bin' "$HOME/.zprofile" || echo 'export PATH="$HOME/.local/bin:$PATH"' >> "$HOME/.zprofile"
  ok "installed ($(gh --version | head -1))"
fi

# 3. Sign in to GitHub
bold "3/6  GitHub sign-in"
if gh auth status >/dev/null 2>&1; then
  ok "signed in as $(gh api user --jq .login)"
else
  note "Your browser will open. Copy the one-time code shown here, paste it on the GitHub page,"
  note "and approve. (Press Return when asked.)"
  gh auth login --hostname github.com --git-protocol https --web
  ok "signed in as $(gh api user --jq .login)"
fi
gh auth setup-git >/dev/null 2>&1 || true

# 4. Download (or update) the website
bold "4/6  The website"
if [ -d "$DEST/.git" ]; then
  git -C "$DEST" fetch -q origin && ok "already downloaded at $DEST (updated)"
else
  if ! gh repo view "$REPO" >/dev/null 2>&1; then
    echo "Your GitHub account doesn't have access to $REPO yet. Ask the site owner to invite"
    echo "$(gh api user --jq .login), accept the invitation in your email, then run this setup again."
    exit 1
  fi
  gh repo clone "$REPO" "$DEST" -- -q
  ok "downloaded to $DEST"
fi
# Name your changes after your GitHub account (no email address is exposed).
LOGIN=$(gh api user --jq .login); GHID=$(gh api user --jq .id); NAME=$(gh api user --jq '.name // .login')
git -C "$DEST" config user.name "$NAME"
git -C "$DEST" config user.email "${GHID}+${LOGIN}@users.noreply.github.com"

# 5. NAS connection: only for people who refresh the impact numbers (at the ranch)
bold "5/6  Dashboard data on the NAS (for using our figures on the website)"
find_data() { for s in /Volumes/*; do for d in "$s/iamthesource/data" "$s/docker/iamthesource/data" "$s/data"; do
  [ -f "$d/management.db" ] && [ -f "$d/cache/extracted.db" ] && { echo "$d"; return 0; }; done; done; return 1; }
if DATA=$(find_data); then
  ok "connected ($DATA)"
else
  printf '  Will you use figures from the M2N dashboard (impact numbers, stats)? (y/N) '
  read -r WANT
  case "$WANT" in
    [yY]*)
      note "Finder will ask you to sign in to the NAS (ranchnas): use your NAS account and tick"
      note "\"Remember this password\". Then open the shared folder that holds iamthesource."
      open "smb://ranchnas" 2>/dev/null || true
      note "Waiting up to 3 minutes for the connection…"
      for _ in $(seq 1 36); do DATA=$(find_data) && break; sleep 5; done
      if [ -n "${DATA:-}" ]; then ok "connected ($DATA)"
      else note "Not connected yet. That's fine: Claude will remind you how when you need the data (at the ranch)."; fi ;;
    *) ok "skipped (not needed for making changes to the website)" ;;
  esac
fi
unset WANT

# 6. Claude
bold "6/6  Claude"
if [ -d "/Applications/Claude.app" ] || [ -d "$HOME/Applications/Claude.app" ]; then
  ok "the Claude app is installed"
else
  note "Install the Claude app: the download page is opening now. Then sign in with your Claude account."
  open "https://claude.ai/download" || true
fi

bold "All set!"
cat <<EOF
  To make a change to the website:
    1. Open the Claude app and go to the "Code" tab.
    2. Choose the folder:  $DEST
    3. Say what you'd like changed, in plain English.
  When it looks right, say "send it for approval". You'll get a preview link to check.
EOF
