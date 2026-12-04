#!/usr/bin/env bash
# Prints the Homebrew cask for a release. Usage: scripts/cask.sh 1.x <sha256>
set -euo pipefail

VERSION="${1:?usage: scripts/cask.sh 1.x sha256}"
SHA256="${2:?usage: scripts/cask.sh 1.x sha256}"

cat <<CASK
cask "ulanzi-mate" do
  version "$VERSION"
  sha256 "$SHA256"

  url "https://github.com/bemble/ulanzi-mate/releases/download/v#{version}/Ulanzi-Mate-#{version}.zip"
  name "Ulanzi Mate"
  desc "Menu-bar companion for Ulanzi VibeKey and D100H controllers"
  homepage "https://github.com/bemble/ulanzi-mate"

  depends_on macos: ">= :sequoia"

  app "Ulanzi Mate.app"

  uninstall quit: "app.ulanzimate"

  zap trash: [
    "~/Library/Application Support/Ulanzi Mate",
    "~/Library/Preferences/app.ulanzimate.plist",
  ]

  caveats <<~EOS
    Ulanzi Mate is not notarized by Apple, so macOS blocks it until you unblock it
    (again after each upgrade):

      xattr -dr com.apple.quarantine "/Applications/Ulanzi Mate.app"

    Or open it once, then click Open Anyway in
    System Settings > Privacy & Security.
  EOS
end
CASK
