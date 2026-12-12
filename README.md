# Party Scroll

A WoW Forever addon. Scroll the mouse wheel to cycle your target through your party.

- Wheel down targets the next party member, wheel up the previous one.
- The order is the order your party frames show, top to bottom, yourself included. With the raid-style party frames that is the Edit Mode "Sort By" setting: by role puts the tank first, then the healer, then damage dealers.
- Only active while you are in a group. Solo, the wheel zooms the camera as usual.
- Works in combat.
- After you target something outside the group (an enemy, an NPC) or clear your target, wheel down starts again from the first member and wheel up from the last. In a raid that is the first or last member of the raid group you last scrolled to.

## Raids

In a raid the wheel scrolls through the members of one raid group: yours, until you move. A second wheel (Shift + mouse wheel by default) moves to the next or previous raid group and targets the member in the same slot there, or the nearest filled slot. Empty raid groups are skipped. Members are in raid order, as the raid group frames show them.

### Tank focus

With **Tank focus** on, in a raid the wheel scrolls only between the raid members assigned Main Tank, in raid order. Scrolling between raid groups is switched off while it applies. If nobody is assigned Main Tank, the raid scrolls as usual. It does nothing in a party. The arrow and outline then mark the tank's Main Tank frame, when the raid frames show those, instead of their frame in the raid groups.

## Options

Options > AddOns > Party Scroll, or `/partyscroll`.

- **Turn off in battlegrounds**: on, the wheel is left alone while you are inside a battleground.
- **Show an arrow**: on (the default), a yellow arrow sits at the left edge of the party or raid frame of the group member you have targeted, however you targeted them.
- **Enhanced selection outline**: on, a yellow border is drawn around that same frame. Three styles: solid line, soft glow, pulsing glow.
- **Preview**: a sample party frame in the panel shows the arrow and outline as currently set.
- **Arrow colour** and **Outline colour**: click a swatch to pick one; "Game default" goes back to the game's own cursor colour.
- **Scroll through group members with**: the mouse wheel alone, or with Shift, Ctrl or Alt held.
- **In a raid, scroll between raid groups with**: off, or one of the same four. The two cannot use the same wheel; the one already taken is greyed out.
- **Tank focus**: see above.
- **Wrap around**, one for each: on, scrolling past the last goes to the first, and the other way. Off, scrolling stops at the ends.

- **Reverse direction**, one for each: on, wheel up goes to the next member (or raid group) and wheel down to the previous one.

While you are in a group, a wheel chosen here stops doing what it did before (camera zoom, an action you bound to it); it comes back when you leave. Nothing in your key bindings is changed.

The same from chat: `/partyscroll plain`, `shift`, `ctrl`, `alt`, `wrap on`, `wrap off`, `group off`, `group shift` (or `ctrl`, `alt`, `plain`), `groupwrap on`, `groupwrap off`, `reverse on`, `reverse off`, `groupreverse on`, `groupreverse off`, `tanks on`, `tanks off`, `bg on`, `bg off` (off turns it off in battlegrounds), `arrow on`, `arrow off`, `outline on`, `outline off`, `outline solid` (or `glow`, `pulse`), `color ffd100` (any RRGGBB), `color reset`, `outlinecolor ffd100`, `outlinecolor reset`. Choices are saved.

## Limits

- In combat the game does not let the addon's targeting code tell which party member you have targeted. If you click a party member during a fight, the next scroll continues from the last member you scrolled to. Out of combat it continues from the member you clicked.
- A member who joins or leaves during combat is picked up when combat ends.
- The wheel still scrolls chat and other windows when the pointer is over them.

## Install

1. Download [PartyScroll.zip](https://github.com/this-Cunningham/party-scroll/releases/latest/download/PartyScroll.zip).
2. Unzip it into `World of Warcraft\_forever_\Interface\AddOns`, so that you end up with `...\AddOns\PartyScroll`.
3. Restart the game.

Updating: replace the folder with the new one, then restart or `/reload`.
