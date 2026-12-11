<div align="center">

# Claude Desktop Portable

**Claude Code and a free LLM gateway in one folder you can carry anywhere.**
Plug in a USB drive on Windows, macOS or Linux, run one script, start coding.

![Windows](https://img.shields.io/badge/Windows-10%2B-0078D6?logo=windows&logoColor=white)
![macOS](https://img.shields.io/badge/macOS-11%2B-000000?logo=apple&logoColor=white)
![Linux](https://img.shields.io/badge/Linux-glibc-FCC624?logo=linux&logoColor=black)
![Drive](https://img.shields.io/badge/drive-exFAT-6E6E6E)
![Install](https://img.shields.io/badge/install-none-2EA44F)

</div>

---

## What it is

Claude Desktop Portable is a self-contained folder. It runs [Claude Code](https://code.claude.com) against your own copy of [FreeLLMAPI](https://github.com/tashfeenahmed/freellmapi), a local gateway that sends each request to free-tier models from dozens of LLM providers.

You can keep the folder on a USB stick, an external disk or an internal drive. Everything it needs comes inside it: Node.js, Python, Git, the gateway and Claude Code. Nothing is installed system-wide, and your existing Claude app is never modified.

> [!IMPORTANT]
> **The answers come from free models, not from Claude.** The kit runs the Claude Code *tool* on models you enable in FreeLLMAPI (Gemini, Groq, and others). Free tiers have rate limits, and FreeLLMAPI moves to another provider when one is busy. FreeLLMAPI describes itself as for personal experimentation, and each provider's own terms still apply.

## Highlights

- **One folder, three systems.** The same folder runs on Windows, macOS (Apple Silicon and Intel) and Linux (x64 and arm64).
- **Set up once per system.** The first run on a system downloads only that system's tools. Later runs start in about 3 seconds.
- **Copy it anywhere.** Drive letters, mount points and paths with spaces all work. Your keys and settings travel with the folder.
- **Nothing installed on the computer.** No admin rights, no PATH changes, no global packages. Build caches go to the system temp folder and are deleted afterwards.
- **Your Claude app stays untouched.** Your Claude Desktop settings, sign-in and chats are left exactly as they are. The kit's Claude Code keeps its own history in the folder.
- **Verified downloads.** Every component is pinned to a version and checked against a SHA-256 checksum before use.
- **Works on exFAT.** Drive limits such as missing symlinks are handled automatically.
- **Resumes after failures.** An interrupted setup continues from where it stopped.
- **One-step reset.** Reset wipes everything except your keys.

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
    D["Claude Desktop<br/>(optional, manual)"] -. gateway mode .-> G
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

4. **First run only.** The kit sets itself up, which takes 5 to 15 minutes. Then the FreeLLMAPI dashboard opens in your browser:
   1. Create the dashboard account.
   2. On the **Keys** page, add API keys for the free providers you want.
   3. Copy your unified key (`freellmapi-…`) and paste it into the kit window.
5. Pick **Claude Code terminal** from the menu and type `claude`.

```
Claude Code portable kit  (mac-arm64, gateway http://127.0.0.1:3001)
  [1] Open the FreeLLMAPI dashboard (providers, keys, models)
  [2] Open Claude Desktop
  [3] Claude Code terminal (uses the gateway)
  [4] Set or change the FreeLLMAPI key
  [5] How to use the gateway in Claude Desktop
  [q] Stop the gateway and quit
```

Keep the kit window open while you work, because the gateway runs there. Quit with **`q`** before you unplug the drive.

## Using it with Claude Desktop (optional)

The kit **never configures Claude Desktop for you**. If you want the free gateway inside the desktop app, connect it yourself:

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
| Windows | It must be installed on each PC once, from [claude.com/download](https://claude.com/download). |
| macOS | It uses the installed `Claude.app`, or a `Claude.app` you place in `runtime/mac-<arch>/` to run it from the drive. |
| Linux (beta) | It uses an installed `claude-desktop`. If there isn't one, the kit can unpack Anthropic's official `.deb` into the folder with no sudo. That copy runs with `--no-sandbox`, because a removable drive can't hold the setuid sandbox helper. |

## Moving between computers

- **Same system type:** plug in and run, with nothing to set up.
- **New system type:** the first run builds `runtime/<new-system>/` once. Your FreeLLMAPI account, provider keys and Claude Code history come with you.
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
├── data/                  Claude Code history and settings, logs, Desktop import file (git-ignored)
└── workspace/             your projects; the Claude Code terminal starts here (git-ignored)
```

## What gets installed

Everything is installed into `runtime/<system>/` and pinned in [`scripts/versions.env`](scripts/versions.env):

| Component | Version | Source |
|---|---|---|
| Node.js | 22.24.0 LTS | nodejs.org |
| Python | 3.12.16 | astral-sh/python-build-standalone |
| Git | 2.56.1 | Git for Windows (PortableGit) · conda-forge on macOS/Linux |
| FreeLLMAPI | v0.16.71 | built from source for each system |
| Claude Code | 2.1.341 | npm `@anthropic-ai/claude-code` |

Disk use is roughly 1.0 to 1.5 GB per system, depending on the drive's cluster size.

## Reset

Reset removes everything the kit created **except `models/`**. Your FreeLLMAPI account, provider keys and encryption key are kept.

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
| macOS (Intel) | Same scripts as Apple Silicon; not yet tested on Intel hardware |
| Linux | Implemented; not yet tested |
| Windows | Implemented; not yet tested |

Bug reports and pull requests are welcome, especially test results from Windows and Linux.

## Credits

- [FreeLLMAPI](https://github.com/tashfeenahmed/freellmapi) by Tashfeen Ahmed, the gateway this kit runs
- [Claude Code](https://code.claude.com) by Anthropic
- [python-build-standalone](https://github.com/astral-sh/python-build-standalone), [Git for Windows](https://gitforwindows.org), [conda-forge](https://conda-forge.org), [Node.js](https://nodejs.org)

## Disclaimer

This is an unofficial community project. It isn't affiliated with, endorsed by or supported by Anthropic. Claude, Claude Code and Claude Desktop are trademarks of Anthropic. You are responsible for following the terms of every service and LLM provider you use with this kit.
