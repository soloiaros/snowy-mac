// Release assets. Server-only: the worker returns these after Polar confirms a
// paid download checkout, so they are never shipped in the static site.
export const DOWNLOADS = Object.freeze({
  download: "https://github.com/soloiaros/snowy-mac/releases/latest/download/Snowy-macOS-arm64.dmg",
  "windows-x64": "https://github.com/soloiaros/snowy-mac/releases/download/windows-v0.1.5.0/Snowy-Setup-x64.exe",
  "windows-arm64": "https://github.com/soloiaros/snowy-mac/releases/download/windows-v0.1.5.0/Snowy-Setup-arm64.exe",
});

// A paid Mac checkout unlocks the DMG. A paid Windows checkout unlocks both
// installers, so a buyer who picked the wrong architecture is not stuck.
export function downloadsFor(context) {
  if (context === "download") return { download: DOWNLOADS.download };
  if (context === "windows-x64" || context === "windows-arm64")
    return { "windows-x64": DOWNLOADS["windows-x64"], "windows-arm64": DOWNLOADS["windows-arm64"] };
  return null;
}
