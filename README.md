# Groove

A personal animated listening room for Sarthak. One procedural HTML scene powers a macOS menu bar app and a Windows tray app. The rotating sleeve label and static reflections are separate. The arm rests off the record when paused. The projected words in the silent demo are a calibration title.

## Preview

Open Groove.html locally. Pause, switch lighting, try a backdrop or use full screen. No audio. For live use, launch the native build. On Mac the app starts directly behind icons with mouse passthrough. Click ◉ in the menu bar for Hide wallpaper or Quit Groove. Reopening the running app also brings up the controls. Windows starts in preview. Select a monitor and then Desktop / preview in its tray menu. Quit restores the desktop by removing Groove's window. It does not write wallpaper, startup or player settings. The Mac window uses the Core Graphics desktop level above wallpaper and below Finder icons. On Windows, Explorer must expose layered desktop icons or a compatible WorkerW. This integration depends on Explorer layout. Return to preview before changing monitors. Restart after Explorer restarts.

## Playback and projection

Mac starts in Spotify mode. If prompted, allow Groove to read Spotify via macOS Automation. To recover from a denial, enable System Settings → Privacy & Security → Automation → Groove → Spotify and reselect Spotify from ◉. The app does not initiate or control playback. On Windows use the tray icon's right-click menu. Windows reads the system Spotify media session, including its thumbnail. On Mac allow Automation for the selected app. Spotify artwork loads only from the HTTPS i.scdn.co/image/ URL supplied by Spotify. Music uses local artwork bytes. No audio capture, playback control or music account credentials. Missing artwork uses the studio sleeve. No live lyric provider is bundled. Load your own authorized UTF-8 .lrc file for the current track, e.g. a timestamp [00:02.50] followed by text. Lines follow reported playback position including seeks, clear after 14 seconds and remain associated with the current track identity for this session. Projection up/down offsets are separate for day and night. Settings are session-only except daily update preference. No timed text appears in live mode without matching input.

## Build

- Mac with Apple Silicon, macOS 13+, Xcode Command Line Tools. Run `bash build.sh`. Open the printed Groove.app. Personal ad hoc signing only, no Developer ID or notarization. If a downloaded app is blocked, review and build from source locally.
- Windows 10 build 19041+ x64 with WebView2 Runtime. Install .NET 8 SDK for source builds. Run `dotnet publish Windows/Groove.csproj -c Release -r win-x64 --self-contained true -o out`. Launch out/Groove.exe. For portable data, copy Preview.cmd beside it and run that launcher in a writable folder. Unsigned personal build.
- Tests require Node 20+ and run with `node test.js`. Windows `Groove.exe --smoke` loads the scene invisibly, checks the shell and session presence, writes smoke.txt under %LOCALAPPDATA%/Groove (or %GROOVE_DATA%/Groove) and exits. No wallpaper attachment or playback changes.

## Private releases

The **Automatically check and download daily** preference starts off. Existing check-only preferences do not authorize downloads. Turn it on to check immediately, at each launch and every 24 hours while running. Turn it off to stop scheduled work. A transfer in progress may finish but the app checks the preference before saving the result. **Check for updates** is available separately, with confirmation before downloading if automatic mode is off.

1. **Access.** Use the official GitHub CLI under Program Files/GitHub CLI on Windows, or the per-user installation below, /opt/homebrew/bin or /usr/local/bin on Mac. Sign in to github.com using the operating system credential store. Groove only proceeds when the active credential source is keyring. It does not accept an environment token or a plaintext hosts.yml credential. Authentication is optional for wallpaper and playback. No login, browser or password prompt is initiated by the background checker.
2. **Detection.** The app looks for the newest published, stable vX.Y.Z release of this private repository with the matching platform, uploaded state, valid asset ID, bounded size and SHA-256 digest. Equal and older versions are ignored.
3. **Staging.** The app verifies size, ZIP header and SHA-256, writes a temporary file and verifies it again before moving it into a folder named after its digest. Mac uses ~/Library/Application Support/Groove/Updates. Windows uses Updates in Groove's data folder. A matching cached ZIP is reused. Damaged copies are set aside. A failed download does not replace the running app. Retry manually or wait for the next scheduled check. Successful downloads remain available on disk while offline.
4. **Installation.** Select Show verified update to recheck and reveal the ZIP. Check the tag, owner and release notes on GitHub. Compare the digest against the release checksum using `shasum -a 256` on Mac or `Get-FileHash -Algorithm SHA256` on Windows. A digest detects corruption but trust in the publisher still depends on the private repository and account controls. No automatic extraction, launch or replacement. Extract into a fresh private folder. On Mac, run `codesign --verify --deep --strict Groove.app` on the extracted app. Mac builds are ad hoc signed and Windows builds are unsigned. Quit Groove, keep the old app or folder as a backup, then install the new copy. If macOS blocks the build, review and build locally.
5. **Verification and rollback.** Confirm the installed version in Finder Get Info or Windows file properties. Launch and verify desktop position, input passthrough, track and cover, then check for updates again. If any check fails, quit the new build and restore the previous copy. Do not discard the backup before verification.

The private CI fixture exercises the actual 0.1.2 archives with a simulated 0.1.1 installation and checks each platform's staging code. It uses a short-lived read-only CI token for fixture retrieval only. Desktop authentication is separate.

Pushes build and test both systems. To publish a reviewed release after successful CI, set VERSION to the next numeric version, for example:

    echo 0.1.4 > VERSION
    git add VERSION
    git commit -m "Release 0.1.4"
    git push origin main
    # Wait for CI success
    git tag v0.1.4
    git push origin v0.1.4

The private tag workflow rebuilds, checks both ZIP digests and version, and creates a release with archives and checksum files. Source pushes alone never replace installed builds. Never commit credentials, album art or lyric files.

Alternatively run Groove from GitHub Actions on main, entering vX.Y.Z matching VERSION. The publish job creates a fresh tag only after both builds pass. Leave the field blank for build-only. Every release runs verify-release.js with read-only permissions against the live private release and checks the updater's selection, downloads, digests, and ZIP contents.

A dedicated release/vX.Y.Z branch pointing to the exact main HEAD can also request a private release. Creating it starts the same two builds and only publishes if VERSION matches, the repo is private, and the tag is new. Ordinary main pushes never publish.

For a Mac preflight run the built Groove.app/Contents/MacOS/Groove --wallpaper-test while the app is closed. This checks an invisible instance for full display coverage, placement below icons, click-through, and menu controls before exiting.

## Mac diagnostics

Run the app with --spotify-check for up to five minutes of invisible, read-only metadata and cover checks on stdout. Use --verify-live for a normal wallpaper launch with ten minutes of diagnostic flags on stdout. The latter only writes a wallpaper image for testing when explicitly passed a private temporary directory matching /private/tmp/Groove-audit.XXXXXX as its last argument. Remove test files after review. Normal application launches write no snapshots or track logs.

## Per-user GitHub CLI on Apple Silicon

Run `bash install-gh.sh` once from the trusted Groove checkout. This installs the official arm64 release in ~/Library/Application Support/Groove/GitHubCLI after checking the official SHA-256 manifest and macOS code signature. It does not alter PATH or require Homebrew, sudo or a browser session. Existing installations are never overwritten. Groove checks the installed file against its local digest on each invocation. Standard Homebrew and /usr/local paths remain available when no private copy exists.

For first-time GitHub access run `"$HOME/Library/Application Support/Groove/GitHubCLI/gh" auth login --web --hostname github.com --git-protocol https --skip-ssh-key` yourself. Decline changing Git credentials. Authorize only the intended account in GitHub, with the system Keychain available. GitHub CLI can fall back to plaintext storage if the Keychain is unavailable. Do not proceed if the Keychain is unavailable. Never send authentication codes or tokens in chat. Keep daily checks disabled until Check for Updates succeeds. No sign-in is required for the wallpaper itself.

## My room

Use **My room · choose original portrait…** in the menu and select the original 1152 × 2048 JPEG. The calibration fits that specific uncropped photograph. In the browser preview choose **My room**. The photo stays on this device and is selected for this session only. **Return to studio** or quitting restores the original scene. No imported image is packaged. Keep personal files outside this checkout.

The full portrait is framed by soft ambient color for landscape displays. Playback rotates the disc under the fixed hardware at 33⅓ rpm. The current cover fills the sleeve and label when available. Missing covers show the original photographed sleeve and label. The track title remains in the Mac menu. Load a matching authorized LRC for each track to project lines onto the right wall. Move the projection with the menu controls. Silent study uses original test art and a light study caption. No lyric service is contacted.
