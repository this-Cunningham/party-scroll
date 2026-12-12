# Party Scroll

WoW Forever addon (interface 16001) in `PartyScroll/`: the mouse wheel cycles your target through your party, and a second wheel moves between raid groups. One Lua file, no libraries, no build. It does nothing else; keep it that way.

| | |
|---|---|
| `.\package.ps1` | zip `PartyScroll/` into `dist/PartyScroll.zip` (the zip opens to the `PartyScroll` folder) |
| `.\install.ps1` | copy `PartyScroll/` into the game's AddOns folder (a new addon needs a client restart; a changed one `/reload`) |

- Targeting is protected: the wheel is bound (override binding, only while in a group) to a `SecureActionButton` of type `target`, and a secure pre-click snippet picks the next unit. Everything the snippet reads is a `ps-*` attribute written out of combat.
- Order: the units of `CompactPartyFrame.memberUnitFrames` top to bottom, so the Edit Mode "Sort By" setting (role, group, alphabetical) is followed. Group order (`player`, `party1`-`4`) when the raid-style party frames are off.
- In combat the list and position cannot be rewritten: a roster or binding change waits for `PLAYER_REGEN_ENABLED`, and a target picked by clicking does not move the cycle's position until combat ends.
- A target outside the group (or none) forgets the slot and keeps the raid group, in and out of combat: `syncPosition()` does it out of combat, the snippet at the next scroll (`UnitPlayerOrPetInParty`/`InRaid` on `target`; `UnitIsUnit` is not in the restricted environment). Those checks are false for yourself, so on the slot in `ps-self` a target you can assist is taken to be you.
- One wheel notch may arrive as a press, a release, or both; the snippet steps once per notch and sets `useOnKeyDown` to match, so the client's "cast on key down" setting does not matter.
- Blizzard source to check against, the client's own UI code: https://github.com/Gethe/wow-ui-source/tree/forever (`SecureTemplates.lua`, `CompactPartyFrame.lua`, `RestrictedEnvironment.lua`).
- Options: a canvas panel registered with `Settings.RegisterCanvasLayoutCategory` (Options > AddOns), the same settings as the slash command. A new setting goes in `PartyScrollDB`, the panel, the slash command, and (if the snippet needs it) a `ps-*` attribute written in `refresh()`.
- Raid: the snippet holds a group position and a slot (`ps-gpos`, `ps-pos`) over `ps-u<group>-<slot>`; clicks `up`/`down` step the slot, `gup`/`gdown` the group. Groups are the non-empty raid subgroups in number order, members by raid index (how `CompactRaidGroup_UpdateUnits` fills the frames). A party is one group. `mod` and `gmod` are never equal: `setMod`/`setGroupMod` refuse, the panel greys the taken choice.
- Marks (`arrow`, `outline`, `outlineStyle` = `solid` / `glow` / `pulse`): `createMarks()` builds an arrow and an outline as unprotected frames; `placeMarks()` lays a set on a frame as the settings say. Two sets exist: `targetMarks` (parent `UIParent`) on the Blizzard group frame whose `unit` is the target (`CompactPartyFrame.memberUnitFrames`, `CompactRaidGroup<g>Member<i>`, `CompactRaidFrame<i>`, `PartyFrame.MemberFrame<i>`), and the options panel's preview on a sample frame. `updateArrow()` places both. Ordinary code reads the target in combat, so the marks follow clicks there too. Never parent marks to a group frame.
- Mark art: the arrow is the game's gamepad navigation cursor (atlas `gamepad-largecursor-white`, tinted and swayed as `SmartNavigationPointerTemplate` does; two drawn `Line` objects if the atlas is missing). The outline is a colour-texture border plus ten one-unit rings of falling alpha (so the corners are filled), pulsed with an alpha animation.
- Colours (`color` for the arrow, `outlineColor` for the outline; each `{r,g,b}`, nil for the game's `GAMEPAD_SMARTNAV_CURSOR_COLOR`): anything drawn in one registers a paint function in `tinted[key]`; `applyColor()` runs them all. Picker: `ColorPickerFrame:SetupColorPickerAndShow`.
- Tank focus (`tanks`): in a raid, `refresh()` makes the group list one group of the members whose `GetRaidRosterInfo` role is `MAINTANK` (`readTanks()`, raid order, up to `SLOTS`), so the snippet needs no change and the raid-group wheel is not bound. No main tank assigned: the normal raid groups. The member wheel is bound even for a single tank. While it applies (`tankActive`), the marks go on the container frame whose `frameType` is `flagged` (the Main Tank / Main Assist frames; `target` frames are their targets and are never marked).
- Battlegrounds (`nobg`): `refresh()` treats the group as empty while `IsInInstance()` reports `pvp`, so no wheel is bound there. Arenas (`arena`) are not included.
- Reverse direction (`reverse`, `greverse`): `refresh()` swaps which click (`up`/`down`, `gup`/`gdown`) each wheel direction is bound to; the snippet does not know about it.

## Publishing

The repository is public; friends download https://github.com/this-Cunningham/party-scroll/releases/latest/download/PartyScroll.zip (the README links it).

- To publish: bump `## Version` in `PartyScroll/PartyScroll.toc`, commit, push, `.\package.ps1`, then `gh release create vX.Y.Z dist/PartyScroll.zip --title "Party Scroll X.Y.Z" --notes "..."`.
- Ask the user before each release.
