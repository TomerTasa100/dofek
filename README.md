<p align="center"><img src="docs/images/banner.png" alt="Dofek: your Mac's pulse, and every Claude thread that needs you. The widget and the strip of circles, joined by a heartbeat line"></p>

<p align="center"><b>English</b> &nbsp;·&nbsp; <a href="README.he.md">עברית</a></p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-15%2B-56AEEB?style=flat-square&labelColor=26262a" alt="macOS 15 or later">
  <img src="https://img.shields.io/badge/Swift-AppKit-E08A6A?style=flat-square&labelColor=26262a" alt="Swift and AppKit">
  <img src="https://img.shields.io/badge/dependencies-none-A08FF5?style=flat-square&labelColor=26262a" alt="No dependencies">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-4CC38A?style=flat-square&labelColor=26262a" alt="MIT license"></a>
</p>

<p align="center"><b>Dofek</b> ("pulse" in Hebrew) is a small native macOS widget.<br>It shows how hard your Mac is working, what you left open, and which Claude thread waits for you.</p>

<p align="center">
  <a href="#the-widget">Widget</a> &nbsp;·&nbsp; <a href="#the-strip">Strip</a> &nbsp;·&nbsp; <a href="#build">Build</a> &nbsp;·&nbsp; <a href="#privacy-what-it-reads-and-what-leaves-the-mac">Privacy</a> &nbsp;·&nbsp; <a href="#optional-picking-a-model-and-an-effort">Model picker</a> &nbsp;·&nbsp; <a href="#inside">Inside</a>
</p>

<p align="center"><img src="docs/images/macbook.png" alt="A MacBook home screen with both parts of Dofek: the widget on the desktop, and the strip of circles at the edge of the screen"></p>

<table>
<tr>
<td width="33%" valign="top"><b>See the load</b><br><br>Processor, memory, disk, heat and battery, split by who is using them: Claude, local models, Docker or everything else.</td>
<td width="33%" valign="top"><b>Close what you forgot</b><br><br>Dev servers, containers and tunnels, grouped by project, with how long each has been open. One click to close.</td>
<td width="33%" valign="top"><b>Know who waits for you</b><br><br>One circle for every Claude project and session, marked when it has a question, a task or something to read.</td>
</tr>
</table>

## The widget

<p align="center"><picture><source media="(prefers-reduced-motion: reduce)" srcset="docs/images/demo-load-still.webp"><img src="docs/images/demo-load.webp" alt="A short demo: the pointer rests on the memory bar and a list opens of what fills it, then a forgotten tunnel is closed in two clicks"></picture></p>

<table>
<tr>
<td width="44%" valign="top"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/widget-dark.png"><img src="docs/images/widget-light.png" width="360" alt="The widget: load, memory, disk, battery, open projects with their servers, and what was closed lately"></picture></td>
<td valign="top">

**Load**<br>
CPU, GPU, heat, battery, and what drains it. When one app keeps the GPU busy, its name.

**Memory and disk**<br>
Split between Claude, local models, Docker and everything else. Rest the pointer on a part to see what is in it. The line under the memory bar says how pressed the memory really is, and turns orange when macOS is moving a lot of it to the disk.

**Local models**<br>
For every model that Ollama holds: its size, whether it runs on the GPU or partly on the CPU, and until when it stays loaded.

**Open now**<br>
Every project with its servers, containers and tunnels, and for how long. Click one to close it. It asks first, and force is always a separate press.

**Recently closed**<br>
Start containers again, or open the folder.

**Colors**<br>
Orange is something open for more than a day, or using at least half a core. Red is a tunnel that is open to the internet.

**Reminders**<br>
A notification about a tunnel open for more than an hour, or a project open for more than a day.

</td>
</tr>
</table>

## The strip

The strip floats at the edge of the screen, with one circle for every Claude project and session. The number in the menu bar is how many of them wait for you. Click it to show or hide the strip, and drag the strip to the left, right or top of the screen.

<p align="center"><picture><source media="(prefers-reduced-motion: reduce)" srcset="docs/images/demo-ask-still.webp"><img src="docs/images/demo-ask.webp" alt="A short demo: a circle gets a yellow ring, and resting the pointer on it shows the question itself"></picture></p>

### What the marks mean

<p align="center"><img src="docs/images/marks.png" alt="Eight circles with their marks: question, to do, unread, working, may be old, open, pull request and quiet"></p>

<details>
<summary>The same as a table</summary>

| Mark | Meaning |
| --- | --- |
| Yellow ring with `?` | It asked you something |
| Yellow ring with an arrow | Something has to be done by you: sign in, upload, run |
| Blue number | Messages you have not read |
| Green dot | Working now |
| Hollow gray dot | May be old: a cloud thread that worked when the Claude app last looked, or a project with newer activity. The card says as of when |
| Dashed ring | Open, with no question that is known |
| Purple badge | An open pull request |
| No mark | Quiet |

</details>

### Rest the pointer on a circle

<table>
<tr>
<td width="50%" align="center" valign="top"><b>A project</b><br><sub>Its threads, grouped by what they need, with the request itself first. A click on a line opens it in the Claude app.</sub><br><br><picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/project-dark.png"><img src="docs/images/project-light.png" width="380" alt="The card of one project, its threads grouped by what they need"></picture></td>
<td width="50%" align="center" valign="top"><b>The queue</b><br><sub>The gray circle collects everything that waits, from all projects: to answer, to do, to read.</sub><br><br><picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/queue-dark.png"><img src="docs/images/queue-light.png" width="380" alt="The queue: everything that waits, grouped into to answer, to do and to read"></picture></td>
</tr>
</table>

### Write first, choose the place later

<p align="center"><picture><source media="(prefers-reduced-motion: reduce)" srcset="docs/images/demo-write-still.webp"><img src="docs/images/demo-write.webp" alt="A short demo: a prompt is written, Dofek suggests the project it belongs to, and a click opens it in Claude"></picture></p>

<table>
<tr>
<td width="46%" valign="top"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/prompt-dark.png"><img src="docs/images/prompt-light.png" width="360" alt="The new prompt panel, with a suggested project"></picture></td>
<td valign="top">

**New prompt**<br>
Dofek suggests where your words belong: a project, a thread, or a new chat. It opens the place in Claude, and never sends the prompt for you.

**Arrange**<br>
Right-click for the edit mode, to reorder, hide, rename, and change colors and symbols.

**Self-check**<br>
If an update of Claude changes its files and Dofek cannot read them, the strip says so instead of looking calm.

</td>
</tr>
</table>

The interface is in English, and so are the words that Dofek looks for when it tells a question from a task. There is also [a version in Hebrew](README.he.md), laid out right to left.

<p align="center"><sub>The interface in the pictures was drawn by the app itself, with invented data. The MacBook around it is an illustration.</sub></p>

## Build

You need a Mac with Apple silicon, macOS 15 or later, and an Xcode with the macOS 26 SDK or later. The glass background appears from macOS 26, and earlier versions get a regular blur.

```bash
git clone https://github.com/TomerTasa100/dofek.git
cd dofek
./build.sh
open Dofek.app
```

There is no Xcode project and there are no dependencies: `build.sh` compiles `Sources/*.swift` and signs the app for your own Mac.

On its first launch Dofek adds itself to the login items. To change that, right-click the widget and turn off **Open at login**. To remove Dofek, turn that off, choose **Quit Dofek** in the same menu and delete the folder.

## Privacy: what it reads, and what leaves the Mac

<p align="center"><img src="docs/images/data.png" alt="Dofek reads macOS counters, Docker and Ollama, and Claude's own files, all on your Mac. Only a new prompt goes out, to Claude, to suggest where it belongs"></p>

Dofek has no server, no account and no analytics. It does read a lot, so here is all of it:

- **System counters:** processes, memory, energy, disk and open ports, directly from macOS.
- **Docker and Ollama:** through Docker's local socket and Ollama's local port.
- **Claude's own files, read only:** session records in `~/.claude/sessions` and `~/Library/Application Support/Claude/claude-code-sessions`, the transcripts of open sessions in `~/.claude/projects`, and the Claude app's page storage (`IndexedDB` and `Local Storage`), for the names and states of projects, threads and chats.

**One feature sends something out.** When you write in "New prompt", Dofek asks a small Claude model where the prompt belongs, through the `claude` command and your own account. It sends the words you wrote, and the names of your projects and threads with a short line about each. This uses a little of your quota. Without the `claude` command nothing is sent, and you choose the place by hand.

**What it writes:** its own settings, and the folder `~/.claude/dofek` if you use the model picker.

**Permissions:** notifications, and optionally Full Disk Access, only to show the size of the Trash. Everything else works without it.

> Claude's files are internal and undocumented. An update of the Claude app can break the strip until the code is adapted. This is an independent project, not made or endorsed by Anthropic.

## Optional: picking a model and an effort

With the mod in [`mods/dofek-picks`](mods/dofek-picks), the cards also get buttons that choose a model and an effort for a project, a thread or a session that runs on this Mac. Without the mod the buttons are not shown.

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/picker-dark.png"><img src="docs/images/picker-light.png" height="460" alt="A project card with buttons for the model and the effort"></picture>
</p>

1. Copy it: `mkdir -p ~/.claude/mods && cp -R mods/dofek-picks ~/.claude/mods/`
2. In `~/.claude/settings.json`, add `~/.claude/mods/dofek-picks` to `CLAUDE_CODE_PLUGIN_DIRS` under `env`. Folders are separated by `:`, and this one should be last, so that a choice by hand wins.
3. Restart Dofek. Sessions that were already open follow the choice only after they are loaded again.

To remove it, take the folder out of that list.

## Inside

<details>
<summary><b>The source files, and what each one does</b></summary>

| File | What it does |
| --- | --- |
| `Probe.swift` | Reads the system's counters, without running commands |
| `Collector.swift` | Decides what belongs to Claude, to models, to Docker and to each project |
| `Closer.swift` | Closes and starts things |
| `WidgetView.swift`, `Detail.swift` | Draw the widget and its detail cards |
| `Notifier.swift` | Reminders about what was forgotten |
| `Talks.swift` | Reads the sessions and decides what each one needs |
| `Vault.swift` | Reads the Claude app's page storage: LevelDB, Snappy and V8 values |
| `Strip.swift`, `Tree.swift`, `Panels.swift` | The strip, its cards, and editing |
| `Looks.swift` | Symbols, colors, and the order arranged by hand |
| `Compose.swift` | The new prompt and the suggested place |
| `Picks.swift` | The choice of a model and an effort |

</details>

<details>
<summary><b>Switches for checking the app without touching the desktop</b></summary>

```bash
app=Dofek.app/Contents/MacOS/Dofek
$app --talk-rules          # the rules of the strip, on invented sessions
$app --rules               # the rules of the reminders, without sending any
$app --model-rules         # what is said about a loaded model
$app --pick-rules          # the rules of the model picker
$app --compose-rules       # the rules of the new prompt
$app --demo /tmp/widget    # draws the widget with invented data
$app --made /tmp/strip     # draws the strip and its cards with invented sessions
```

`--dump`, `--render`, `--details`, `--talks` and `--talk-audit` show your real projects and conversations, so look before you share what they print or draw. `--press` really closes things.

</details>

## License

[MIT](LICENSE)
