#!/bin/bash
# First setup of the bare-metal macOS for working on this repo there: Apple's Command Line Tools
# (git, swift; headless, no Homebrew, no GUI dialog), a clone of this repo, and Claude Code (native
# installer). Run from Terminal:
#   curl -fsSL https://raw.githubusercontent.com/v1cferr/macos-on-arc/main/tools/mac-bootstrap.sh | bash
set -euo pipefail

if ! xcode-select -p >/dev/null 2>&1 || ! git --version >/dev/null 2>&1; then
  echo "== Command Line Tools (asks for your password once)"
  flag=/tmp/.com.apple.dt.CommandLineTools.installondemand.in-progress
  sudo touch "$flag"  # makes softwareupdate list the CLT package without the GUI prompt
  label=$(softwareupdate -l 2>/dev/null | awk -F'Label: ' '/Label: Command Line Tools/{print $2}' | sort -V | tail -1)
  [[ -n $label ]] || { sudo rm -f "$flag"; echo "no Command Line Tools in softwareupdate; try xcode-select --install"; exit 1; }
  sudo softwareupdate -i "$label" --verbose
  sudo rm -f "$flag"
fi
git --version
swift --version 2>&1 | head -1

echo "== repo"
mkdir -p "$HOME/Projects"
if [[ -d $HOME/Projects/macos-on-arc/.git ]]; then
  git -C "$HOME/Projects/macos-on-arc" pull --ff-only
else
  git clone https://github.com/v1cferr/macos-on-arc.git "$HOME/Projects/macos-on-arc"
fi

echo "== Claude Code"
command -v claude >/dev/null || curl -fsSL https://claude.ai/install.sh | bash

echo
echo "Done. Next: cd ~/Projects/macos-on-arc && claude   (CLAUDE.md there has the context)"
echo "Report and benchmark: tools/arc-report.sh"
