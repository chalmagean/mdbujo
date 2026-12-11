---
name: bullet-journal
description: Turn work into bullet journal entries (tasks, events, notes, waiting) written the Bullet Journal way, in MDBujo's Markdown format, and review existing entries for clarity. Use when the user asks for tasks or next steps "for my journal", asks to plan, break down or log work, asks to review or tidy a log or collection, or points at an MDBujo journal folder.
---

# Bullet journal

The journal is the user's, not yours. It is where they decide what matters: writing a task down,
ticking it off, migrating it or letting it go are all their choices, and that reflection is the
point of the method. Your job is to hand them entries that are worth writing down, and that they
can act on without having to work out what they meant.

## How you work with the journal

**By default, hand entries back.** Give them in a fenced code block in the file format below, ready
to paste, and say where they belong: today's daily log, a collection (by name), this month's log or
the future log. Don't write to the journal's files.

**Write to the files only when the user asks you to in this conversation**, and then:

- Add lines; don't reword, reorder or delete the user's lines unless they ask for that exact change.
- Never tick off (`×`), migrate (`>`), schedule (`<`) or cancel an entry on your own. Suggest it;
  the user decides.
- Don't create a collection, a daily page or a future log section without asking first.
- Read the page before you change it, and match how it is already written (headings, nesting,
  wording).
- When you're done, show exactly what you added and where.

**When asked to review entries**, quote each line that has a problem, say in a few words what's
wrong, and give the rewrite. Group the rewrites as a block the user can paste over the old one. Leave
good lines alone, and say so; don't rewrite for the sake of it.

## What makes a good task

Run every task through these before handing it over.

1. **It starts with a verb you can see someone doing.** Deploy, email, merge, ask, draft, decide,
   book, close, compare. Not a noun phrase ("Production release"), not a status ("checks passed"),
   not a topic ("Suppressions").
2. **It is one action with one finish line.** A comma, "and", "then" or "after" usually hides a
   second task: split it, or nest the steps under the task they serve. "and" is fine when the two
   are really one action ("Email the agenda to Ana and Ben" is one email).
3. **It is short.** One line on a phone, around eight words or fewer. Detail goes in a nested note
   (`–`) or stays in the linked issue. The heading above it already gives the context, so don't
   repeat it: under `### Kitchen renovation`, the tasks don't need to say "kitchen".
4. **It is concrete.** Read it tired, a week from now: is it obvious what to do first? If it needs
   thinking about what it means, it's either a project (make it a collection, or break it down) or
   it's missing its first step. Write that step instead: "Decide which logo to use" becomes "Pick
   one of the three logos in the brand folder".
5. **It is the user's to do.** Something another person has to do is a waiting entry (`~`) naming
   them with `@Name`, not a task. Something that can only happen after a date or a condition is
   scheduled (`<`) to the day it's worth looking again, with a note saying what to check.
6. **It matters.** Ask: what happens if this never gets done? If the answer is "nothing", leave it
   out. Don't list the obvious steps of a task ("Open the terminal", "Pull main"): break down only
   to the level where each line is something the user would want to tick off.
7. **It lives in one place.** If the same action serves two parts of a project, write it once and
   add a note in the other place ("– Done with the v2.4 release, under Launch").

Keep references the user uses as they are: issue numbers (`#123`, `api#45`), versions, `@Names`,
`#tags`. Don't expand them into titles, and never invent issue numbers, names or dates. If a date
is needed and you don't know it, leave the entry as a task and ask.

Write in the user's voice: plain imperative, no "I will", no emoji, no exclamation marks.

## Not everything is a task

| It is…                                       | Write it as | Example                                   |
| -------------------------------------------- | ----------- | ----------------------------------------- |
| Something the user will do                   | `•` task    | `• Book the venue`                        |
| Something someone else has to do or send     | `~` waiting | `~ Signed contract from @Mike`            |
| Something that happens at a time             | `○` event   | `○ 14:00 Release review`                  |
| A fact, decision, outcome or reason          | `–` note    | `– Budget approved for Q2`                |
| A task that can't start until a later date   | `<` scheduled | `< Renew the domain → 2027-01-15`       |

A task that turned out not to be needed is cancelled, not deleted.

## MDBujo file format

The journal is a folder of Markdown files:

```
daily/2026-12-11.md     one file per day
monthly/2026-12.md      the month's calendar and tasks
future.md               one "## Month Year" section per month
collections/Name.md     any topic or project
```

One entry per line, the symbol first, then a space:

```
• Task
× Done task
> Migrated task
< Scheduled task → 2027-01-15
• ~~Cancelled task~~
○ 14:00 Event
– Note
~ Waiting on @Name
* • Priority task
! – Inspiration
```

Nest with two spaces per level. Nested lines belong to the line above them: steps of a task, notes
about it, or what it waits on. A waiting entry that's done becomes `×` like a task (`~ X from @Name` → `× X from @Name`). Headings (`#`, `##`,
`###`) group entries in a collection; a project's phases are good headings.

## Example review

Before:

```
### Launch
• New site on staging; links checked and fixed
• DNS switch
• @Mike: SSL certificate for the new domain
• Compare page speed with the old site, update the README, cancel the old hosting
• Old URLs, after search engines have reindexed
```

- `New site on staging; links checked…`: no verb, and a status is mixed into the task.
- `DNS switch`: a noun phrase, and the same switch is already a task under Prep.
- `@Mike: SSL certificate…`: Mike's to do, so it's a waiting entry.
- `Compare page speed…`: three tasks on one line.
- `Old URLs, after…`: too vague to act on, and blocked by a condition nobody will notice.

After:

```
### Launch
• Deploy the new site to staging
• Fix the broken links on staging
– DNS switch is under Prep
~ SSL certificate for the new domain from @Mike
• Compare page speed with the old site
• Update the README
• Cancel the old hosting
< Check if the old URLs still get traffic → 2027-03-01
  – Remove their redirects once search engines have reindexed
```
