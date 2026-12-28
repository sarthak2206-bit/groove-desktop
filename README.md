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

Daily update checks are opt-in at launch and every 24 hours while open. Check for updates also works manually. Install the official GitHub CLI at its normal location under Program Files/GitHub CLI, /opt/homebrew/bin or /usr/local/bin and authenticate to github.com using a credential-store-backed account with read access to this private repository. Prefer a dedicated repository-scoped read-only credential where supported. Check gh auth status. Groove invokes gh api, never stores tokens, and does not need GitHub for playback. No published release, offline or unauthorized access may all report unavailable.

Only stable vX.Y.Z releases newer than VERSION qualify. The menu offers a download after checking the exact platform filename and GitHub asset metadata. Review the private tag, owner and changes before accepting. Groove verifies size and SHA-256 before staging in Downloads (Mac) or Groove/Updates in the data folder (Windows). The digest guards against corruption. It does not independently authenticate the publisher. Trust depends on the private repo and GitHub access controls. Nothing downloaded is run automatically. Quit, expand the ZIP to a new directory and replace the app manually, retaining the old copy for rollback. No unsigned unattended installation.

Pushes build and test both systems. To publish a reviewed release after successful CI, set VERSION to the next numeric version, for example:

    echo 0.1.3 > VERSION
    git add VERSION
    git commit -m "Release 0.1.3"
    git push origin main
    # Wait for CI success
    git tag v0.1.3
    git push origin v0.1.3

The private tag workflow rebuilds, checks both ZIP digests and version, and creates a release with archives and checksum files. Source pushes alone never replace installed builds. Never commit credentials, album art or lyric files.

Alternatively run Groove from GitHub Actions on main, entering vX.Y.Z matching VERSION. The publish job creates a fresh tag only after both builds pass. Leave the field blank for build-only. Every release runs verify-release.js with read-only permissions against the live private release and checks the updater's selection, downloads, digests, and ZIP contents.

A dedicated release/vX.Y.Z branch pointing to the exact main HEAD can also request a private release. Creating it starts the same two builds and only publishes if VERSION matches, the repo is private, and the tag is new. Ordinary main pushes never publish.

For a Mac preflight run the built Groove.app/Contents/MacOS/Groove --wallpaper-test while the app is closed. This checks an invisible instance for full display coverage, placement below icons, click-through, and menu controls before exiting.

## Mac diagnostics

Run the app with --spotify-check for up to five minutes of invisible, read-only metadata and cover checks on stdout. Use --verify-live for a normal wallpaper launch with ten minutes of diagnostic flags on stdout. The latter only writes a wallpaper image for testing when explicitly passed a private temporary directory matching /private/tmp/Groove-audit.XXXXXX as its last argument. Remove test files after review. Normal application launches write no snapshots or track logs.

## Per-user GitHub CLI on Apple Silicon

Run `bash install-gh.sh` once from the trusted Groove checkout. This installs the official arm64 release in ~/Library/Application Support/Groove/GitHubCLI after checking the official SHA-256 manifest and macOS code signature. It does not alter PATH or require Homebrew, sudo or a browser session. Existing installations are never overwritten. Groove checks the installed file against its local digest on each invocation. Standard Homebrew and /usr/local paths remain available when no private copy exists.

For first-time GitHub access run `"$HOME/Library/Application Support/Groove/GitHubCLI/gh" auth login --web --hostname github.com --git-protocol https --skip-ssh-key` yourself. Decline changing Git credentials. Authorize only the intended account in GitHub, with the system Keychain available. GitHub CLI can fall back to plaintext storage if the Keychain is unavailable. Do not proceed if the Keychain is unavailable. Never send authentication codes or tokens in chat. Keep daily checks disabled until Check for Updates succeeds. No sign-in is required for the wallpaper itself.
