# MDBujo

A native bullet journal for Mac and iPhone that stores everything as plain Markdown files.

It's also folder based so you can easily keep multiple separate journals, and share them between
your devices through iCloud Drive.

![The same day's log, with tasks, events and notes, in MDBujo on a Mac and an iPhone](docs/mockup.png)

## Build & run

For a Mac with Apple silicon and macOS 26 (for the iPhone app, see [iPhone](#iphone)):

```sh
scripts/test.sh        # core logic tests
scripts/build-app.sh   # builds build/MDBujo.app
open build/MDBujo.app
```

Only the Xcode Command Line Tools are needed (no Xcode, no SwiftPM). To install, drag
`build/MDBujo.app` into `/Applications`.

## Journals

**File ▸ Open Journal Folder…** (⌘O): pick the folder to keep the journal in. The journal's files
go directly in that folder. Each journal opens in its own window. The journals open when you quit
reopen at launch, each window where it was and at its size.

```
Acme Corp/
  daily/2026-12-02.md     daily log, one file per day
  monthly/2026-12.md      monthly log: calendar + tasks
  future.md               future log: one "## Month Year" section per month
  collections/Ideas.md    collections: any topic page
```

Spelling is checked as you type. For a journal in another language, turn it off with
**Edit ▸ Check Spelling While Typing**; each journal remembers its own choice.

### iCloud

Keep the journal's folder in iCloud Drive to share it between devices. Changes made to a page on two
devices are merged line by line; when both changed the same line, both versions are kept. A page
iCloud hasn't downloaded yet can't be edited until it has.

## iPhone

The iPhone app needs iOS 26, and Xcode to install it:

1. Put `DEVELOPMENT_TEAM = your team ID` in a file called `Signing.local.xcconfig` (git ignores it).
2. Open `MDBujo.xcodeproj` in Xcode and run it on your iPhone.
3. Pick the journal's folder in iCloud Drive.

Pages are edited in place like on the Mac. Tap a task's square to tick it off, and use the bar above
the keyboard for the other symbols and to indent.

Swipe in from the left edge for the sidebar: search, the logs, Waiting, the calendar, collections and
people. At the bottom it shows whether the open page has reached iCloud, with buttons to open another
journal and to change the [look](#look).

Scheduling tasks, folding, name suggestions, the / menu and creating collections are only on the Mac.

`scripts/check-ios.sh` checks that the iPhone app compiles.

## Symbols

| Type        | In the file                   | Shortcut               | Or type      |
| ----------- | ----------------------------- | ---------------------- | ------------ |
| Task        | `• Call the accountant`       | ⌘1                     | `. `         |
| Done        | `× Call the accountant`       | ⌘D or click the square | `x `         |
| Migrated    | `> Call the accountant`       | ⌘> (⇧⌘.)               | `> `         |
| Scheduled   | `< Renew domain → 2027-01-15` | ⌘⇧S                    | `< `         |
| Cancelled   | `• ~~Old idea~~`              | ⌘⇧X                    |              |
| Event       | `○ 14:00 Dentist`             | ⌘2                     | `o `         |
| Note        | `– Meeting moved to Friday`   | ⌘3                     | `- `         |
| Waiting     | `~ Contract back from @Mike`  | ⌘4                     | `~ `         |
| Priority    | `* • Important task`          | ⌥⌘1                    | `* . `       |
| Inspiration | `! – Big idea`                | ⌥⌘2                    | `! - `       |

A task's `•` is shown as a square on the page; the file keeps the `•`.
Markdown checkboxes work too: type or paste `[ ]` for a task, or `[x]` for a done one. Other Markdown
lists you paste become notes.

⌥-click a bullet to fold or unfold what's nested under it.

### The / menu

Type `/` at the start of a line or after a space, like in Notion, for a list of what you can make
the line. Keep typing to narrow it down (`/ev`, `/h2`, `/todo`, `/quote`), ↑ ↓ to choose, Return or
Tab (or a click) to pick, Escape to close it and keep the `/` as text. The command typed is taken out
of the line; picking a type sets it, so `/task` on a task leaves it a task. A `/` inside a word or a
path (`and/or`, `12/04`, `https://`) doesn't open it, and neither does one in code.

The list has two groups. With nothing typed, Markdown comes first; while you type, the group with the
best match does.

- **Markdown:** heading 1–6, numbered list, quote, divider, table, code block, and, put where the `/`
  was with the caret in between, bold, italic, strikethrough, inline code, link and image
  (`**|**`, `[|]()`, `![|]()`).
- **MDBujo:** task (to-do), event, note (bulleted list), waiting, done, migrated, cancelled, priority,
  inspiration, and Schedule… on an open task.

### Markdown blocks

- **Numbered lists:** `1. First`. Return goes on with `2. `, Return on an empty item ends the list,
  and Tab nests an item in a list of its own, starting at 1.
- **Quotes:** `>Quoted text`, with **no space** after the `>`, since `> text` is a migrated task.
  Markdown reads both spellings as a quote, so other apps show it as one. Quotes are shown with a bar
  on the left; Return goes on with another `>`, and Return on an empty one ends the quote.
- **Dividers:** `---` (or `***`, `___`) alone on a line is drawn as a line across the page. Picked
  from the / menu under a line of text, it gets a blank line above it, so Markdown doesn't read the
  text as a heading.
- **Tables:** `| Name | Age |` rows, shown in a monospaced font with the header row in bold. Tab goes
  to the next cell, then the next row; Tab in the last cell adds a row.
- **Headings 4–6** look like heading 3.
- **Images** are written as `![alt](path)` and shown like links; the picture itself isn't shown.

## View modes

The button next to the search field (or **View ▸ View Mode**, and ⌘E to go round them) shows a page
three ways, like Obsidian. The file is the same in all three; each journal remembers its mode.

- **Hybrid** (the default, Obsidian's Live Preview): styled, with Markdown's markers (`**`, `*`, `~~`,
  backticks, a heading's `#`, a link's `[`, `](…)`) hidden, except on the lines you're editing.
- **Rendered** (Reading view): the same with every marker hidden, and read-only; tasks can still be
  ticked by clicking their square, and links, @mentions and `→ dates` still open.
- **Raw Markdown:** the text exactly as in the file, with every `•`, `>`, `---` and marker in its
  place, only coloured.

On the iPhone pages are shown as before (close to Hybrid, with the markers faint instead of hidden).

## Code blocks

Type ` ``` ` and a language, like ` ```rust `, then Return: the closing fence is added for you. Code
is coloured like on GitHub, light or dark to match the theme, and nothing in it counts as a task,
a heading or a person. Rust, Swift, Ruby, Python, JavaScript, TypeScript, Go, C, C++, C#,
Objective-C, Java, Kotlin, Scala, Dart, PHP, Zig, Lua, Elixir, Haskell, R, shell, SQL, JSON, YAML,
TOML, HTML, CSS, Dockerfile, Makefile and diff are recognised, by name or the usual short form
(`rs`, `rb`, `py`, `ts`, `sh`…). Any other language is shown uncoloured.

## People

Write `@Mike` to mention someone. A name is one word, optionally followed by an initial with a
dot to tell two people apart: `@John D.` (in `@Ana You need to go`, the name is Ana). Case doesn't
matter. After `@`, the names you've used before are listed under the caret: ↑ ↓ to choose, Return
or Tab (or a click) to pick, Escape to close.

Everyone mentioned is listed under **People** in the sidebar. Click a name there, or an `@mention` on
the page, or search `@Mike` or `@John D.`, to see every line that mentions them, grouped by page.

## Waiting

Mark a task `~` when it's in someone else's hands: `~ Contract back from @Mike`. Waiting entries
don't count towards the red "to migrate" pills, but they do move to a new month like open tasks.
⌘D or clicking the `~` marks one done. **Waiting** in the sidebar lists every open one, grouped by the
people it mentions.

## Look

On the Mac, **Settings** (⌘,) has three tabs:

- **Theme:** System (follows macOS light/dark), Paper, Linen, Graphite, Midnight, Solarized Light,
  Solarized Dark or Nord. A theme colours the whole window: page, sidebar, calendar and title bar.
- **Headings:** size and weight for `#`, `##` and `###` (deeper headings follow `###`).
- **Paper:** plain, dot grid, square grid or ruled lines. With a grid, lines and columns snap to it.
  The size sets the grid, or the line height on plain paper.

The iPhone has the same choices, plus text size and line spacing, under the text size button at the
bottom of the sidebar. Each device keeps its own look.

## Migration

- **Every day:** a fresh page for today is created. Open tasks on earlier days stay where they are;
  copy what you still need, with whatever context it needs, and mark the originals `>`.
  Past days with open tasks show a red pill in the sidebar and on the calendar until every task
  is `>`, `×`, `<` or cancelled.
- **Every month (automatic):** the new monthly log takes the open tasks from earlier monthly logs, plus
  that month's section of the future log.
- **Schedule** (⌘⇧S): sends a task to a future day, or to a month (the future log, or this month's log).

## Navigation

| Go to                      | Shortcut                     |
| -------------------------- | ---------------------------- |
| Today                      | ⌘T                           |
| Previous / next day        | ⌥⌘← / ⌥⌘→                    |
| Monthly log                | ⇧⌘M                          |
| Future log                 | ⇧⌘L                          |
| New collection             | ⇧⌘N                          |
| Any day                    | the calendar in the sidebar  |
| Anything in the journal    | the search field at the top  |
| The open page's file       | ⇧⌘R (shows it in Finder)     |

**Quick capture:** ⌃⌥B from any app adds an entry to today's page. It goes to the journal window you
used last; pick another from the journal menu under the field, or with ⌘1–⌘9. Start the entry
with `- `, `o ` or `x ` for a note, event or done task; anything else is added as a task.
