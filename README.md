# דופק · Dofek

<p dir="rtl"><b>דופק</b> הוא ווידג'ט לשולחן העבודה של המק. הוא מראה כמה המחשב מתאמץ ומי מחזיק את הזיכרון, איזה שרתים וקונטיינרים נשארו פתוחים, ואיזה שרשור או סשן של Claude מחכה לכם, ולמה בדיוק.</p>

**Dofek** ("pulse" in Hebrew) is a small native macOS widget with two parts:

- **The widget** sits on the desktop and shows how hard the Mac is working, who holds the memory, and which dev servers, containers and tunnels you left open.
- **The strip** floats at the edge of the screen, with one circle for every Claude project and session, and tells you which of them needs you and for what.

> The interface is in Hebrew only, and laid out right to left. This README is in English so that anyone can read the code and build on it.

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/widget-dark.png"><img src="docs/images/widget-light.png" height="560" alt="The widget: load, memory, disk, battery, open projects with their servers, and what was closed lately"></picture>
  &nbsp;&nbsp;
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/project-dark.png"><img src="docs/images/project-light.png" height="560" alt="The strip of circles with the card of one project open, its threads grouped by what they need"></picture>
</p>

<p align="center"><sub>Drawn by the app itself with invented data. On the desktop the background is glass, which a picture like this cannot show.</sub></p>

## The widget

- **Load:** CPU, GPU, heat, battery, and what drains it. When one app keeps the GPU busy, its name.
- **Memory and disk:** split between Claude, local models, Docker and everything else. Rest the pointer on a part to see what is in it. The line under the memory bar says how pressed the memory really is, and turns orange when macOS is moving a lot of it to the disk.
- **Local models:** for every model that Ollama holds, its size, whether it runs on the GPU or partly on the CPU, and until when it stays loaded.
- **Open now:** every project with its servers, containers and tunnels, and for how long. Click one to close it. It asks first, and force is always a separate press.
- **Closed lately:** start containers again, or open the folder.
- **Colors:** orange is something open for more than a day, or using at least half a core. Red is a tunnel that is open to the internet.
- **Reminders:** a notification about a tunnel open for more than an hour, or a project open for more than a day.

## The strip

The number in the menu bar is how many sessions and threads wait for you. Click it to show or hide the strip, and drag the strip to the right, left or top of the screen.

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

- **Card:** rest the pointer on a circle to see its threads, grouped by what they need, with the request itself first. A click on a line opens it in the Claude app.
- **Queue:** the gray circle collects everything that waits, from all projects: to answer, to do, to read.
- **New prompt:** write first, and Dofek suggests where it belongs: a project, a thread, or a new chat. It opens the place in Claude. It never sends the prompt for you.
- **Arrange:** right-click for the edit mode, to reorder, hide, rename, and change colors and symbols.
- **Self-check:** if an update of Claude changes its files and Dofek cannot read them, the strip says so instead of looking calm.

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/queue-dark.png"><img src="docs/images/queue-light.png" height="420" alt="The queue: everything that waits, grouped into to answer, to do and to read"></picture>
  &nbsp;&nbsp;
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/prompt-dark.png"><img src="docs/images/prompt-light.png" height="260" alt="The new prompt panel, with a suggested project"></picture>
</p>

## Build

You need a Mac with Apple silicon, macOS 15 or later, and an Xcode with the macOS 26 SDK or later. The glass background appears from macOS 26, and earlier versions get a regular blur.

```bash
git clone -b hebrew https://github.com/TomerTasa100/dofek.git
cd dofek
./build.sh
open Dofek.app
```

There is no Xcode project and there are no dependencies: `build.sh` compiles `Sources/*.swift` and signs the app for your own Mac.

On its first launch Dofek adds itself to the login items. To change that, right-click the widget and turn off "הפעלה עם הדלקת המק". To remove Dofek, turn that off, quit it from the same menu ("סגירת הווידג'ט") and delete the folder.

## Privacy: what it reads, and what leaves the Mac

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

The app also has switches for checking it without touching the desktop:

```bash
app=Dofek.app/Contents/MacOS/Dofek
$app --talk-rules          # the rules of the strip, on invented sessions
$app --rules               # the rules of the reminders, without sending any
$app --model-rules         # what is said about a loaded model
$app --pick-rules          # the rules of the model picker
$app --demo /tmp/widget    # draws the widget with invented data
```

`--dump`, `--render`, `--details`, `--talks` and `--talk-audit` show your real projects and conversations, so look before you share what they print or draw. `--press` really closes things.

## License

[MIT](LICENSE)
