# Soji's Guild Group Intent (WoW: Forever)

Choose the dungeons you'd run and the roles you can play. When **3+ different guildies** can fill roles
for the same dungeon, they can post it to guild chat with one click, e.g.

> [GGI] Ruins of Lordaeron, need 2 DPS (with Aldor, Mira, Zed)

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
- **Group alerts** (footer) toggles the dialog that offers to post a ready group to guild chat.
- Hover a dungeon to see who is signed up and what is still missing; a green bar marks a dungeon a group can form for.

**Hiding a character** (bank alts, characters you're not focusing on): click the **eye** in the title bar to show every character, each with an eye of its own. An open green eye means it is on the list; click it to hide the character (a struck grey eye), and again to bring it back. Hidden characters leave the list and stop signalling; their dungeons and roles are remembered. Click the title-bar eye again when you're done (or use `/ggi hide <name>` and `/ggi unhide <name>`). Your last visible character can't be hidden.

Any number of your characters can be live at once, but **one player fills only one slot per group**: two alts chosen for the same dungeon count as one
person (the group needs 3 different players).
`/ggi withdraw` clears every choice on every character.

While you're in a party, raid or dungeon, signalling **pauses** for all your characters. Your choices are kept,
and it resumes by itself once you're out.

**Looking hours:** drag the two handles at the bottom of the window to set a start and stop time, and click the
button beside them to choose **During these hours** or **Outside these hours**.
Signalling pauses the rest of the time. Times use your computer's clock.

When another guildie is running a newer version, a gold bar at the bottom of the window says so.

When a group can form, everyone in it gets a **Ready check** showing who is in and whether they have readied up, what is
still needed and the exact message. Click **Ready** within 30 seconds; when the whole group is ready, the last one to click posts it to
guild chat. Anyone who hasn't readied up in time is treated as having backed out. **Back out** takes you out of that group only, and the others carry on without you. (The game only lets addons post to guild chat from a click.)

## Minimise and the minimap button
- **`—` in the title bar** (or `/ggi bar`, or right-click the minimap button) folds the window into a slim
  compact bar: a status-coloured party icon, class crests for your live characters, and up to three dungeon chips such as
  `RFC 2/3` or `WC ready`. Drag it anywhere; the window and the bar remember their own positions. Click the
  bar (or its square button) to expand; right-click it to put it away.
- **Minimap button**: a party-of-three glyph on the standard round button, no text. Grey = not signalling,
  green = live, pulsing gold = a group is ready. Left-click opens/closes the window, right-click toggles the
  bar, drag moves it round the minimap. `/ggi minimap` hides or restores it.

## Commands
`/ggi bar` · `/ggi minimap` · `/ggi hide <name>` · `/ggi unhide <name>` · `/ggi hidden` (list) · `/ggi withdraw` · `/ggi announce on/off` (group alerts) · `/ggi cooldown <min>` · `/ggi add <dungeon>` (everyone must add
the same name) · `/ggi remove <dungeon>` · `/ggi forget <character>` · `/ggi status`

## Notes
The dungeon list is seeded with the known Forever dungeons; add anything missing with `/ggi add <name>` (everyone in the guild must add the same name). If the client blocks addon messaging or guild posts, the addon says so in chat.

## Feedback
Found a bug or have an idea? Open an issue on this repository.

## License
All rights reserved. You are welcome to install and use the addon; please do not copy, modify or re-upload it. See [LICENSE](LICENSE).
