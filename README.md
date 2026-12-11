# Claude Code portable kit (Windows, macOS, Linux)

This folder runs Claude Code against **FreeLLMAPI**. FreeLLMAPI is a gateway on your own computer that sends each request to free-tier LLM providers. Keep the folder on a USB stick, an external drive or an internal disk, and copy or move it anywhere.

> **Free models, not Claude.** The requests are answered by the free models you enable in FreeLLMAPI (Gemini, Groq, ...), not by Anthropic's Claude models. Free tiers have rate limits, so FreeLLMAPI switches to another provider when one is busy. The FreeLLMAPI project says it is for personal experimentation, and each provider's own terms still apply.

## Start

| System | How to start |
|---|---|
| Windows | Double-click `windows.bat` |
| macOS | Open Terminal, type `bash `, drag `mac.sh` into the window and press Return |
| Linux | `bash /path/to/kit/linux.sh` |

**First run on each system type** sets up that system's tools in `runtime/<system>/`. It downloads about 300 MB and builds FreeLLMAPI, which takes 5 to 15 minutes. It downloads **only** what that system needs. Later runs start in seconds.

**First run ever:**
1. The FreeLLMAPI dashboard opens in your browser.
2. Create the dashboard account.
3. Add API keys for the free providers you want.
4. Copy your unified key (`freellmapi-...`) and paste it into the kit window.

After that you get a menu:

```
[1] Open the FreeLLMAPI dashboard   [2] Open Claude Desktop
[3] Claude Code terminal            [4] Set or change the FreeLLMAPI key
[5] How to use the gateway in Claude Desktop   [q] Stop the gateway and quit
```

Keep the kit window open while you work, because the gateway runs there. Quit with `q` before you unplug the drive.

## Moving between computers and systems

- Copy or move the whole folder anywhere. Drive letters and mount paths don't matter.
- On a new **system type** (for example a Windows kit opened on a Mac), the first run sets up `runtime/mac-arm64/` once. Your FreeLLMAPI keys, dashboard account and settings in `models/` come along automatically.
- Use one computer at a time. If the kit wasn't shut down cleanly on another computer, it warns you before continuing.

## Your Claude app is never changed

The kit writes nothing into Claude Desktop: no settings, no policies, no registry keys. It also never starts Claude Desktop with gateway settings. Your normal Claude.ai sign-in and your chats stay as they are.

To use the free gateway *inside* Claude Desktop, you choose to do that yourself (menu option 5):
1. In Claude Desktop, go to **Developer → Configure Third-Party Inference → Import configuration**.
2. Pick `data/claude-desktop/freellmapi-gateway.json`. To enter the values by hand instead, the base URL is `http://127.0.0.1:3001`, with **no `/v1`**.

Claude Desktop keeps a separate chat list for each mode. Switching to the gateway hides your Claude.ai chats, but doesn't delete them, and you can switch back from the sign-in screen.

**Menu option 3** (the Claude Code terminal) avoids Claude Desktop entirely. It uses its own settings and history in `data/claude-config`, not your `~/.claude`.

### Claude Desktop on each system

| System | Where Claude Desktop runs |
|---|---|
| Windows | It must be installed on each PC once (claude.com/download). It cannot run from a drive. |
| macOS | It uses the installed `Claude.app`. If none is installed, you can put `Claude.app` in `runtime/mac-arm64/` (or `mac-x64`) and the kit runs it from the drive. |
| Linux (beta) | It uses an installed `claude-desktop`. If none is installed, the kit can unpack Anthropic's official `.deb` into `runtime/linux-x64/claude-desktop` with no sudo. That copy runs with `--no-sandbox`, because a USB drive can't hold the sandbox helper. |

Claude Desktop's own chat history always stays on each computer.

## Folders

```
windows.bat  linux.sh  mac.sh  README.md
scripts/     launchers, setup, reset, versions.env (pinned versions and checksums)
runtime/     tools per system, created on first run there:
             windows-x64/ mac-arm64/ mac-x64/ linux-x64/ linux-arm64/
             each has node/ python/ git/ freellmapi/ claude-code/ bin/
models/      FreeLLMAPI database, provider keys (encrypted), encryption key, unified key  (KEPT by reset)
data/        Claude Code history and settings, logs, Claude Desktop import file
workspace/   your projects (the Claude Code terminal starts here)
```

## Reset

Reset deletes `runtime/`, `data/` and **`workspace/`**, and keeps `models/`. Copy your projects out of `workspace/` first.
- **Windows:** `scripts\reset.bat`
- **macOS or Linux:** `bash scripts/reset.sh`

Both ask you to type `RESET`. After a reset, the next run sets up again from scratch. Your FreeLLMAPI keys and account are still there.

## Drive and system requirements

- **Format the drive as exFAT** so all three systems can read and write it. A Mac can only read NTFS drives, and FAT32 is slow with a 4 GB file limit. The kit avoids exFAT's limits (no symlinks) by building on the computer's temp folder first.
- Prefer a fast USB 3 drive. The kit holds many small files.
- **Windows:** Windows 10 1803 or newer, 64-bit. Windows on ARM uses the x64 tools through emulation.
- **macOS:** 11 or newer, on Apple Silicon or Intel.
- **Linux:** a glibc distribution (Ubuntu, Debian, Fedora, ...), x64 or arm64, with `curl` and `tar` installed. Alpine (musl) isn't supported. If the drive is mounted `noexec`, programs can't run from it.
- An internet connection is needed for the first setup and for the free LLM providers.

## Security

`models/freellmapi/` holds your provider keys and the key that decrypts them. Anyone with the drive can use them, so:
- encrypt the drive (BitLocker To Go, or an encrypted disk image), or
- keep the drive safe.

The gateway only listens on `127.0.0.1`, so other computers on the network can't reach it.

## Changing ports or versions

- **Port:** edit `KIT_PORT` in `models/freellmapi/kit.env`. If you imported the config into Claude Desktop, import it again afterwards.
- **Versions:** edit the version and its SHA-256 together in `scripts/versions.env`, then delete the matching `runtime/<system>/.done-<name>` and `.ready` files so the next run rebuilds that part.
