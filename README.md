# Guild Group Intent (WoW: Forever)

Tick the dungeons you'd run and the roles you can play. When **3+ different guildies** can fill roles
for the same dungeon, exactly one of them posts to guild chat, e.g.

> [GGI] 3 guildies are up for Ruins of Lordaeron: Tank Aldor; Healer Mira; DPS Zed. Still need: 2 DPS. Whisper them or form up!

## Install
Copy the `GuildGroupIntent` folder into `World of Warcraft/_forever_/Interface/AddOns/`
(guides disagree on the folder name; use whichever holds your Forever AddOns). TOC interface is `16001`.
Every guildie who wants to take part needs the addon.

## Use
`/ggi` opens one pane: a row per character, a button per dungeon (KDS, RoL, DM, BRD, ...). Every character
you log into with the addon appears as a row automatically. Everything is a single click:
- **Click a dungeon button** to toggle it for that character. A character with at least one dungeon and one
  role is live (its row is highlighted); there is no on/off switch.
- **T / H / D** on a row toggles that role for that character.
- **Level filter** (footer) limits each character to dungeons in its level range.
- **Auto-announce** (footer) toggles whether you may be the one who posts to guild chat.
- Hover a dungeon to see who is signed up and what is still missing; a green bar marks a dungeon a group can form for.

**Hiding a character** (bank alts, characters you're not focusing on): click the small **eye** icon at the right edge of its row (or `/ggi hide <name>`). It leaves the list and stops signalling; its dungeons and roles are remembered. A **Hidden: N** button appears at the bottom; click it to show hidden characters dimmed, each with an open-eye icon to restore it (or `/ggi unhide <name>`). Your last visible character can't be hidden.

Any number of your characters can be live at once, and but **one player fills only one slot per group**: two alts ticked for the same dungeon count as one
person (the group needs 3 different players).
`/ggi withdraw` unticks everything on every character.

How the announcer is chosen: every client sees the same signals, so all of them compute the same group and
agree that the player holding the lowest-sorted signup (among those with auto-announce on) announces.
It waits 2-5 s and stands down if someone else already did. The same group is never announced twice; a group
that re-forms waits out a cooldown.

## Minimise and the minimap button
- **`—` in the title bar** (or `/ggi bar`, or right-click the minimap button) folds the window into a slim
  compact bar: a status dot, class crests for your live characters, and up to three dungeon chips such as
  `RFC 2/3` or `WC ready`. Drag it anywhere; the window and the bar remember their own positions. Click the
  bar (or its square button) to expand; right-click it to put it away.
- **Minimap button**: a party-of-three glyph on the standard round button, no text. Grey = not signalling,
  green = live, pulsing gold = a group is ready. Left-click opens/closes the window, right-click toggles the
  bar, drag moves it round the minimap. `/ggi minimap` hides or restores it.

## Commands
`/ggi bar` · `/ggi minimap` · `/ggi hide <name>` · `/ggi unhide <name>` · `/ggi hidden` (list) · `/ggi withdraw` · `/ggi announce on/off` · `/ggi cooldown <min>` · `/ggi add <dungeon>` (everyone must add
the same name) · `/ggi remove <dungeon>` · `/ggi forget <character>` · `/ggi status`

## Notes
The dungeon list is seeded with the known Forever dungeons; add anything missing with `/ggi add <name>` (everyone in the guild must add the same name). If the client blocks addon messaging or guild posts from timers, the addon says so in chat.

## Feedback
Found a bug or have an idea? Open an issue on this repository.

## License
All rights reserved. You are welcome to install and use the addon; please do not copy, modify or re-upload it. See [LICENSE](LICENSE).
