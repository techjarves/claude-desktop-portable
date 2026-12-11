<div align="center">

# Claude Desktop Portable

**Claude Code and a free LLM gateway in one folder you can carry anywhere.**
Plug in a USB drive on Windows, macOS or Linux, run one script, start coding.

![Windows](https://img.shields.io/badge/Windows-10%2B-0078D6?logo=windows&logoColor=white)
![macOS](https://img.shields.io/badge/macOS-11%2B-000000?logo=apple&logoColor=white)
![Linux](https://img.shields.io/badge/Linux-glibc-FCC624?logo=linux&logoColor=black)
![Drive](https://img.shields.io/badge/drive-exFAT-6E6E6E)

</div>

---

## What it is

Claude Desktop Portable is a self-contained folder. It runs [Claude Code](https://code.claude.com) against your own copy of [FreeLLMAPI](https://github.com/tashfeenahmed/freellmapi), a local gateway that sends each request to free-tier models from dozens of LLM providers.

You can keep the folder on a USB stick, an external disk or an internal drive. Setup puts Node.js, Python, Git, the gateway and Claude Code inside the kit. It also downloads and installs Claude Desktop if the launcher cannot find it.

> [!IMPORTANT]
> **The answers come from free models, not from Claude.** The kit runs the Claude Code *tool* on models you enable in FreeLLMAPI (Gemini, Groq, and others). Free tiers have rate limits, and FreeLLMAPI moves to another provider when one is busy. FreeLLMAPI describes itself as for personal experimentation, and each provider's own terms still apply.

## Highlights

- **One folder, three systems.** The same folder runs on Windows, macOS (Apple Silicon and Intel) and Linux (x64 and arm64).
- **Set up once per system.** The first run on a system downloads only that system's tools. Later runs start in about 3–4 seconds.
- **Copy it anywhere.** Drive letters, mount points and paths with spaces all work. Your keys and settings travel with the folder.
- **Automatic Claude Desktop setup.** The launcher fetches the official installer for this computer when Claude Desktop is missing. Installing the Linux desktop app can require sudo.
- **Your Claude app stays untouched.** Your Claude Desktop settings, sign-in and chats are left exactly as they are. The kit's Claude Code keeps its own history in the folder.
- **Verified downloads.** The runtime uses pinned versions and SHA-256 or package integrity checks. The Claude Desktop setup uses the current official installer, with macOS and Windows signature checks and a published package checksum on Linux.
- **Works on exFAT.** Drive limits such as missing symlinks are handled automatically.
- **Resumes after failures.** An interrupted setup continues from where it stopped.
- **One-step reset.** Reset clears the kit’s generated folders and keeps your keys.

## How it works

```mermaid
flowchart LR
    subgraph Drive["Portable folder"]
        L["windows.bat / mac.sh / linux.sh"] --> R["runtime/&lt;system&gt;<br/>Node · Python · Git"]
        R --> G["FreeLLMAPI gateway<br/>127.0.0.1:3001"]
        R --> C["Claude Code"]
        M[("models/<br/>keys &amp; settings")] --- G
    end
    C -- Anthropic Messages API --> G
    D["Claude Desktop kit window<br/>(own data folder)"] -- gateway mode --> G
    G --> P["Free LLM providers<br/>Gemini · Groq · ..."]
```

1. The launcher detects the system and CPU, then uses `runtime/<system>/`. If that folder is missing, the launcher builds it once.
2. FreeLLMAPI starts in the background, listening only on `127.0.0.1`. Its database, with your provider keys encrypted, lives in `models/`.
3. Claude Code connects to the gateway through the Anthropic Messages API. FreeLLMAPI routes each request to a free model and fails over when a provider is rate-limited.

## Quick start

1. **Prepare a drive.** Format it as **exFAT** so all three systems can read and write it.
2. **Copy this repository onto it**, either with `git clone` or by downloading the ZIP.
3. **Run the launcher for your system:**

   | System | Command |
   |---|---|
   | Windows | Double-click **`windows.bat`** |
   | macOS | In Terminal: `bash /Volumes/<drive>/claude-desktop-portable/mac.sh` |
   | Linux | `bash /media/<you>/<drive>/claude-desktop-portable/linux.sh` |

4. **First run only.** The kit sets up its tools and installs Claude Desktop if it is missing. The Desktop download can add a few minutes. Then the FreeLLMAPI dashboard opens in your browser:
   1. Create the dashboard account.
   2. On the **Keys** page, add API keys for the free providers you want.
   3. Copy your unified key (`freellmapi-…`) and paste it into the kit window.
5. Pick **option 2** to open the kit's own Claude Desktop window, already connected to the gateway, or **Claude Code terminal** and type `claude` to use the gateway from the terminal.

```
Claude Code portable kit  (mac-arm64, gateway http://127.0.0.1:3001)
  [1] Open the FreeLLMAPI dashboard (providers, keys, models)
  [2] Open the kit's Claude Desktop window (uses the gateway; chats stay in the kit)
  [3] Claude Code terminal (uses the gateway)
  [4] Set or change the FreeLLMAPI key
  [5] How to use the gateway in your own Claude Desktop instead
  [q] Stop the gateway and quit
```

Keep the kit window open while you work, because the gateway runs there. Quit with **`q`** before you unplug the drive.

## Claude Desktop: the kit window

Menu option 2 opens a **second, separate Claude Desktop window**. It's already connected to the gateway, so there's nothing to import or sign in to.

- It runs the installed Claude Desktop with its own data folder, `data/claude-desktop/<system>/`, on the drive. Its chats, projects and settings stay in the kit and move with the folder. They were tested surviving a move to another path and running from exFAT (macOS), and a change of drive letter and path (Windows).
- **Your own Claude app is not changed.** Its sign-in, settings and chats stay where they are. Both apps can run at the same time.
- The kit writes the gateway settings into the kit window's folder before every start. The app locks the key to each computer's keychain, so a fresh copy is needed on every computer.
- Keep the kit terminal open while you use the window, because the gateway runs there.

Things to know:

| | |
|---|---|
| Chat and Code only | On every system the kit window is set to `desktopHome: no-vm`: chat and the Code tab work, Cowork (its VM, file analysis, scheduled tasks) is off. That keeps the 7–9 GB VM image off the drive. On Windows Cowork can't work from the kit anyway, because its Windows service only looks in your own `%LOCALAPPDATA%\Claude-3p`. Your own Claude app keeps Cowork. |
| Your installed app | The kit window runs your installed Claude Desktop, so it is also set to `disableAutoUpdates: true` (it doesn't update your app; your app still updates itself) and `isLocalDevMcpEnabled: false` (it doesn't register its browser-extension helper with your browsers, so no local MCP servers in the kit window). |
| Drive space | About 300–600 MB for the Claude Code the kit window downloads into its folder, plus your chats. |
| macOS Dock | If only the kit window is running, clicking the Claude icon brings up the kit window. To open your normal app as well, quit the kit window first, or run `open -n -a Claude`. |
| macOS logs | Claude Desktop always writes its gateway-mode logs to `~/Library/Logs/Claude-3p`, and the kit can't change that. These are log files only, not chats or settings. |
| Windows | Claude Desktop on Windows keeps gateway-mode data in `%LOCALAPPDATA%\Claude-3p`, whatever data folder it's given. So the kit starts the installed `claude.exe` directly, with `LOCALAPPDATA` and `APPDATA` pointing into `data\claude-desktop\windows\` for that one process. Your own `Claude-3p` folder, sign-in and chats are not touched. The kit window has local MCP servers, auto-updates and Cowork turned off: otherwise it would point your browsers' Claude extension at the drive, update your installed app, and look for its VM in your own folder. Your own app still updates itself. |
| Windows: shared files | The kit window runs as your installed Claude package. The only shared files it was seen writing are the graphics driver's shader cache in `%LOCALAPPDATA%\Packages\Claude_pzs8sxrjxfjjc\LocalCache\LocalLow` (cache files, also used by your own app). Its own messages go to `data\logs\claude-desktop*.log`. Tested with the Microsoft Store/MSIX install; the older per-user install in `%LOCALAPPDATA%\AnthropicClaude` is supported by the script but not yet tested. |
| Windows: long paths | The kit window creates paths longer than 260 characters, which some copy tools refuse. To copy or move the kit, use `robocopy <from> <to> /E`. `scripts\reset.bat` deletes them correctly. |
| Reset | The kit window's chats live in `data/`, so a reset deletes them. Close the kit window before you reset. |

### Use the gateway in your own Claude Desktop instead (manual)

If you'd rather have the gateway in your normal app:

1. Open **Claude Desktop → Developer → Configure Third-Party Inference**.
2. Choose **Import configuration** and select `data/claude-desktop/freellmapi-gateway.json`. The kit writes this file. Or enter the values by hand:

   | Field | Value |
   |---|---|
   | Inference provider | Gateway |
   | Gateway base URL | `http://127.0.0.1:3001` (no `/v1`) |
   | API key | your `freellmapi-…` key |

Claude Desktop has two separate modes: your normal Claude.ai sign-in, and third-party gateway. Each mode keeps its own chat list. Switching hides the other mode's chats, but doesn't delete them, and you can switch back from the sign-in screen.

| System | Where Claude Desktop runs |
|---|---|
| Windows | Setup installs the official MSIX for the current user. |
| macOS | Setup installs into `~/Applications`. It can also use a `Claude.app` you place in `runtime/mac-<arch>/`. |
| Linux (beta) | Setup installs Anthropic's official `.deb` via `apt-get` on Ubuntu or Debian. It can also open an existing kit copy. |

If the Desktop install fails, the rest of the kit remains available. Choose **option 2** to retry.

## Moving between computers

- **Same system type:** the portable runtime is ready. On a new computer, setup installs Claude Desktop if it is missing.
- **New system type:** the first run builds `runtime/<new-system>/` once. Your FreeLLMAPI account, provider keys and Claude Code history come with you. The kit window keeps one data folder per system (`data/claude-desktop/mac/`, `linux/`, `windows/`), so its chats move between Macs, between Linux PCs or between Windows PCs, but not from one system type to another.
- **One computer at a time.** The gateway's database must not be opened twice. If the kit wasn't shut down cleanly elsewhere, it warns you before continuing.

## Folder layout

```
claude-desktop-portable/
├── windows.bat            Windows launcher
├── mac.sh                 macOS launcher
├── linux.sh               Linux launcher
├── README.md
├── scripts/
│   ├── reset.bat          reset on Windows
│   ├── reset.sh           reset on macOS and Linux
│   ├── versions.env       pinned versions and SHA-256 checksums
│   └── lib/               setup and launcher logic
├── runtime/               created per system on first run (git-ignored)
│   ├── windows-x64/       node/ python/ git/ freellmapi/ claude-code/ bin/
│   ├── mac-arm64/  mac-x64/
│   └── linux-x64/  linux-arm64/
├── models/                FreeLLMAPI database, encrypted provider keys, kit.env (git-ignored)
├── data/                  Claude Code history, logs, Desktop import file and the kit window's
│                          Claude Desktop data in claude-desktop/<system>/ (git-ignored)
└── workspace/             your projects; the Claude Code terminal starts here (git-ignored)
```

## What gets installed

The portable runtime components live in `runtime/<system>/` and are pinned in [`scripts/versions.env`](scripts/versions.env):

| Component | Version | Source |
|---|---|---|
| Node.js | 22.24.0 LTS | nodejs.org |
| Python | 3.12.16 | astral-sh/python-build-standalone |
| Git | 2.56.1 | Git for Windows (PortableGit) · conda-forge on macOS/Linux |
| FreeLLMAPI | v0.16.71 | built from source for each system |
| Claude Code | 2.1.341 | npm `@anthropic-ai/claude-code` |

Disk use is roughly 1.0 to 1.5 GB per system, depending on the drive's cluster size.

## Reset

Reset removes the kit’s generated folders and keeps `models/`, including your FreeLLMAPI account, provider keys and encryption key. Claude Desktop installed on the computer stays available after reset.

```bash
bash scripts/reset.sh       # macOS and Linux
```
```bat
scripts\reset.bat           :: Windows
```

> [!WARNING]
> Reset deletes `runtime/`, `data/` and **`workspace/`**. Copy any projects you want to keep out of `workspace/` first. You must type `RESET` to confirm.

## Requirements

| | Minimum |
|---|---|
| Windows | Windows 10 1803 or newer, 64-bit (Windows on ARM runs the x64 tools through emulation) |
| macOS | macOS 11 or newer, Apple Silicon or Intel |
| Linux | A glibc distribution (Ubuntu, Debian, Fedora, …), x64 or arm64, with `curl` and `tar` |
| Drive | exFAT recommended; USB 3 for reasonable speed |
| Network | Needed for first-time setup and for the LLM providers |

Alpine and other musl-based distributions aren't supported. On macOS, an NTFS drive is read-only and can't hold the kit.

## Configuration

| What | Where |
|---|---|
| Gateway port | `KIT_PORT` in `models/freellmapi/kit.env` (default `3001`). If you change it, re-import the Claude Desktop config. |
| Component versions | `scripts/versions.env`. Change a version and its checksum together, then delete `runtime/<system>/.done-<name>` and `.ready` to rebuild that part. |
| Providers, models, routing | The FreeLLMAPI dashboard (menu option 1) |

## Troubleshooting

| Problem | Fix |
|---|---|
| `port 3001 is already used` | Close the other program, or change `KIT_PORT` in `models/freellmapi/kit.env`. |
| `529 Overloaded` / `no_providers_configured` | Add at least one provider key on the dashboard's **Keys** page. |
| Linux: `Permission denied` when starting tools | The drive is mounted `noexec`. Remount it without that option. |
| Windows: the script is blocked | Right-click `windows.bat` → **Properties** → **Unblock**. |
| Windows: `git` says `detected dubious ownership` on the drive | exFAT does not record file owners, so git refuses to work in a clone there. Run `git config --global --add safe.directory <drive>:/<kit folder>` once (for example `D:/claude-kit`). Only needed for `git pull`; the kit itself does not use git on its own folder. |
| The drive disconnected while the kit was running | Unplug and replug it (try another USB port), then run the launcher again. Setup resumes, and `scripts\reset.bat` clears anything left half-written. |
| Setup stopped halfway | Run the launcher again. It resumes from the step that failed. |
| Anything else | Check `data/logs/freellmapi.log`. |

## Security

- `models/freellmapi/` holds your provider keys **and** the key that decrypts them. Anyone with the drive can use them, so encrypt the drive (BitLocker To Go, FileVault or LUKS on an encrypted volume) or keep it somewhere safe.
- The gateway listens only on `127.0.0.1`, so other computers on your network can't reach it.
- `models/`, `data/`, `runtime/` and `workspace/` are git-ignored. Your keys are never committed.

## Project status

| Platform | Status |
|---|---|
| macOS (Apple Silicon) | Tested end-to-end from an exFAT drive: setup, resume, gateway, Claude Code, relocation, reset |
| macOS kit window (option 2) | Tested on Apple Silicon: separate instance, gateway mode, chats kept after moving the folder, runs from exFAT |
| Windows 11 (x64) | Tested end-to-end on an NTFS drive: first-time setup (about 5 minutes), second launch (about 4 seconds), gateway start/stop and reuse, port-in-use error, key prompt, Claude Code terminal (option 3), reset (keeps `models\`). Also tested from a `git clone` on an exFAT USB 3.2 stick (SanDisk, 57 GB): setup about 11 minutes, second launch about 3.5 seconds, Claude Code terminal, kit window, reset (about 2 minutes). |
| Windows kit window (option 2) | Tested with Claude Desktop 19.9903.1 (MSIX): separate instance next to your own app, gateway mode (requests show in FreeLLMAPI), "already open" check, chats kept after closing and after a drive-letter/path change, your own Claude folders, `Claude-3p` and registry unchanged. Cowork VM: does not start from the kit (the VM service looks in your own `Claude-3p`), so it is turned off. Not yet tested: the older `AnthropicClaude` install. |
| Automatic Claude Desktop install | Windows: download and Anthropic signature check tested; the install step itself (`Add-AppxPackage`) not run, because Claude was already installed. macOS and Linux: not yet tested |
| macOS (Intel) | Same scripts as Apple Silicon; not yet tested on Intel hardware |
| Linux | Implemented; not yet tested |

Bug reports and pull requests are welcome, especially test results from Linux.

## Credits

- [FreeLLMAPI](https://github.com/tashfeenahmed/freellmapi) by Tashfeen Ahmed, the gateway this kit runs
- [Claude Code](https://code.claude.com) by Anthropic
- [python-build-standalone](https://github.com/astral-sh/python-build-standalone), [Git for Windows](https://gitforwindows.org), [conda-forge](https://conda-forge.org), [Node.js](https://nodejs.org)

## Disclaimer

This is an unofficial community project. It isn't affiliated with, endorsed by or supported by Anthropic. Claude, Claude Code and Claude Desktop are trademarks of Anthropic. You are responsible for following the terms of every service and LLM provider you use with this kit.
