# How Chest works

Notes on the approach, the alternatives that were ruled out, and what was measured, all on macOS 27.0.1. The code: `MenuBarSwitches` (hiding), `MenuBarPositions` (placing), `MenuBarItems` (reading and pressing items), `MenuBarLayoutObserver` (watching the menu bar), `FileAccess` (the protected files), `ChestController` (the dot, drag and drop, the drawer), `ChestCore` (pure logic with tests).

## Why the old approach broke

Ice hid items with a divider status item about 10,000 points wide that pushed everything left of it off screen. macOS 27 moved menu bar layout into a system process, `MenuBarAgent`, which draws every item into one window per menu bar. It places a wide item only while it fits, draws items that do not fit on top of it, and never pushes anything off screen.

## Approaches considered

### Assessment-mode restriction (Ellipsis, Thaw, holzBar)

`MenuBarAgent` serves the menu bar half of exam mode over XPC; the private framework `MenuBarClientCore` wraps it as `MBAssessmentModeConfiguration` and `MBAssessmentModeAssertion`. While an assertion is live, only allow-listed apps show items. No permission is needed, but:

- Focus and Control Center's camera, microphone and screen recording indicator disappear while anything is hidden. Only the small dot beside the clock stays.
- Every app that does not run from `/Applications` disappears too, whatever the allow list says (`~/Applications` does not count).
- The clock does not open Notification Center.
- The allow list is a snapshot of running apps, so new apps are hidden until it is renewed.

Ways around the indicator were looked for and not found. The XPC message carries an `origin`; 1 is assessment, 0 is accepted but hides nothing, 2 and up are rejected. System items go by name (`battery`, `bluetooth`, `clock`, `displays`, `keyboard`, `volume`, `wifi`, `screenMirroring`, `primaryBentoBox`) and none names the indicator. The services that deal with it (`HideAttachedAVModule`, `AVModuleProvider`) need Apple-only entitlements.

### A panel over the items

Leaves the system alone, but the items keep their space, the panel has to match a translucent, wallpaper-tinted menu bar, and clicks have to be blocked. Not pursued.

### System Settings' own switches (chosen)

System Settings › Menu Bar › Allow in the Menu Bar has a switch per app. Switching an app off removes its items and nothing else. Measured: with Do Not Disturb on, an app hidden this way left Focus in place (exam mode removed it); apps outside `/Applications` stayed; the clock still opened Notification Center.

## Hiding app items

The list lives in Control Center's group container:

```
~/Library/Group Containers/group.com.apple.controlcenter/Library/Preferences/group.com.apple.controlcenter.plist
key: trackedApplications (data: a binary property list)
```

The data is an array alternating keys and entries:

```
[ {bundle: {_0: "com.example.app"}},
  {isAllowed: true,
   location: {bundle: {_0: "com.example.app"}},
   menuItemLocations: [ {bundle: {_0: "com.example.app"}} ]},
  ... ]
```

An ad-hoc signed app outside `/Applications` has `{adhocBinary: {_0: {relative: "file:///…/MacOS/App"}}}` as its location instead.

- The container is protected. Chest gets at this one file once the user picks it in an Open panel (see [Permissions](#permissions)); Full Disk Access opens it too.
- Writing through CFPreferences with the file's absolute path (what `defaults write <path>` does) goes through cfprefsd, and `MenuBarAgent` applies it within a second. `UserDefaults(suiteName: "group.com.apple.controlcenter")` does not work without Apple's app group entitlement: it reads and writes a different file.
- `MenuBarAgent` creates every entry and matches items by `menuItemLocations`. An entry written from scratch is ignored and replaced, so Chest only flips `isAllowed` on existing entries and writes every other field back untouched (`AllowList`, tested).
- An entry is keyed by the app System Settings shows, which is not always the process that draws the item. Reported cases: AirBuddy (`AirBuddyHelper`), Arq (`ArqMonitor`) and Apple's Passwords (`PasswordsMenuBarExtra`, in `Passwords.app/Contents/Library/LoginItems`); Fantastical was reported too and is presumably the same, unconfirmed. Measured with a fixture app in `/Applications` holding a helper in `Contents/Library/LoginItems`: the entry is keyed by the outer app (`{bundle: {_0: "…Wing6"}}`) and lists the helper only under `menuItemLocations` (`[{bundle: {_0: "…Wing6Helper"}}]`), while Accessibility, the window list and `MenuBarAgent`'s positions (`status:…Wing6Helper::Item-0`) all name the helper. An ad-hoc signed copy in `~/Applications` got an entry keyed by the helper itself, with its binary as the location. So Chest finds an app's entry by its key or, for an app with no entry of its own, by a bundle ID among the item locations; it switches every entry that matches, and counts an item as switched on if any of them is. An app with an entry of its own is switched by it alone, as before, even if another entry lists it (one run from a terminal can be listed under the terminal): switching that other entry would switch its app's items too. Looking at keys only, the helper looked unlisted, and Refresh Menu Bar could never list it. The drawer shows such a helper under its app's name and icon.
- One entry can list items of several processes (an app and its helper). Switching it switches them all, so they go and come back together: one shown left of the dot while the chest is open brings the others into the menu bar even if they are in the drawer. So taking one out of the chest for good (removing it, or dragging it out right of the dot) takes the others sharing its switch out too; keeping them would hide it again with them at the next close or launch.
- An app has an entry once `MenuBarAgent` lists it, usually as soon as its item appears. An app it has seen before, or one whose entry was removed, is listed again when `MenuBarAgent` starts. So for an unlisted app Chest offers **Refresh Menu Bar**, which terminates `MenuBarAgent`; launchd starts it again at once and the menu bar blinks once.

- CFPreferences keeps what it read, and `MenuBarAgent` adds entries while Chest runs. A list written back from a stale copy drops them, and `MenuBarAgent` takes those apps for new ones. So Chest synchronizes before every read.

Entries also go away behind Chest's back. System Settings' Menu Bar pane removes, as it opens, the entries of apps it can't find in a permanent place (a temporary folder), and `MenuBarAgent` then draws their items. When Chest finds an item it hides drawn with no entry, it restarts `MenuBarAgent` (at most every 30 seconds) to list it again, then switches the new entry off: an entry `MenuBarAgent` makes is allowed by default. An item Chest hides that is drawn with its switch on was switched back on by the user in System Settings, where Chest's hiding shows as the switch being off; Chest lets it go.

Once, with about 70 apps in the list, `MenuBarAgent` stopped applying changes until it was restarted: the file had the new value and every item stayed where it was, for every app. The trigger was not found (a burst of 15 new apps, System Settings' Menu Bar page and repeated switching did not bring it back). So after switching items off, Chest checks a second and a half later that they left the menu bar, and if not restarts `MenuBarAgent` once (at most every 30 seconds), as Refresh Menu Bar does.

## Hiding system items

System items are not in the list. Each checkbox under Menu Bar Controls is backed by its own preference. To find one: toggle the checkbox in System Settings, compare the preferences before and after, then write each changed key alone to see which one takes. These need no file access.

Most are items `MenuBarAgent` draws itself (`SystemItems`, tested). Over Accessibility their slot holds a hosting view instead of an app element, and the menu extra under it carries an identifier, `com.apple.menuextra.<name>`, which Chest uses as their bundle ID. Each checkbox is a key in `com.apple.controlcenter`, current host: 8 hides the item, 2 shows it (or shows it when active, for items with that choice), 18 always shows it, and a missing key is the item's default. `MenuBarAgent` applies a change at once. Hiding keeps the value it replaced, in Chest's own preferences so it outlasts a crash, and showing puts that back rather than a value of Chest's. Their positions are kept as `module:<key>`.

| Item | Identifier | Key |
|---|---|---|
| Wi-Fi | `com.apple.menuextra.wifi` | `WiFi` |
| Bluetooth | `com.apple.menuextra.bluetooth` | `Bluetooth` |
| AirDrop | `com.apple.menuextra.airdrop` | `AirDrop` |
| Focus | `com.apple.menuextra.focusmode` | `FocusModes` |
| Screen Mirroring | `com.apple.menuextra.screen-mirroring` | `ScreenMirroring` |
| Display | `com.apple.menuextra.display` | `Display` |
| Sound | `com.apple.menuextra.sound` | `Sound` |
| Now Playing | `com.apple.menuextra.now-playing` | `NowPlaying` |
| Fast User Switching | `com.apple.menuextra.user` | `UserSwitcher` |
| Timer | `com.apple.menuextra.timer` | `Timer` |
| Time Machine | `com.apple.menuextra.TimeMachine` | `TimeMachine` |
| VPN | `com.apple.menuextra.vpn` | `VPN` |

The clock and Control Center have no checkbox and stay. Time Machine and VPN show an item only with a backup destination or a VPN set up, which the machine this was measured on lacked (a disk image and a local SMB share were both refused as destinations). Their keys were measured by toggling their checkboxes; their identifiers are the ones `MenuBarAgent` and Control Center carry beside the others (Time Machine's alone is capitalised), not read from a drawn item. Battery and the others of a portable Mac were not there either. Controls added from the Control Gallery are `MenuBarAgent`'s too (`:com.apple.clock:…:<UUID>`), with no switch: Chest can't take them, but they count when it keeps the dot at the left end.

The rest belong to processes of their own:

| Item | Owner in the menu bar | Switch |
|---|---|---|
| Spotlight | `com.apple.campo` | `MenuItemHidden` (bool, `true` hides) in `com.apple.Spotlight`, current host |
| Text Input | `com.apple.TextInputMenuAgent` | `visible` (bool, `false` hides) in `com.apple.TextInputMenu`, any host |
| Weather | `com.apple.weather.menu` | `Weather` in `com.apple.controlcenter`, plus its login item |

Weather's item belongs to a login item of the Weather app (`WeatherMenu.app`), run by launchd. Its key alone does nothing: System Settings writes it and also unregisters or registers the login item. Chest writes the key, so System Settings shows the choice, then stops the job with `launchctl bootout gui/<uid>/com.apple.weather.menu` (killing the process alone gets it restarted) or launches the app. Login starts the job again, and Chest switches it off again when the item shows up.

## Placing items

`MenuBarAgent` keeps a position for every item in the `com.apple.MenuBar` group container:

```
~/Library/Group Containers/com.apple.MenuBar/Library/Preferences/com.apple.MenuBar.plist
key: TrailingItemPreferredPositions (dictionary)
  "status:<bundle ID>::<autosave name>" => 213     an app's status item
  "module:Clock" => 0                              MenuBarAgent's own items
```

A position is a distance from the right end of the menu bar, so a larger one sits further left. A program run outside a bundle (`swift run`) is named by its process name instead of a bundle ID. The values are only rewritten when an item moves, so they can be stale, but their order matches the menu bar.

An item that is switched back on goes to its position. So Chest places an item dragged out of the drawer by writing a position halfway between its new neighbours' (`PreferredPositions`, tested) while the item is still switched off, then switching it on. Measured: written through CFPreferences with the file's absolute path, as with the allow list, it took effect the next time the item was switched on, between two items or at either end. Nothing is dragged on the user's behalf. CFPreferences caches this file too, and `MenuBarAgent` writes it while Chest runs, so Chest synchronizes before reading it.

An item that comes back from the drawer, or is removed from Chest, gets a position just right of the dot first, so the dot stays the leftmost of what is shown and what the item opens hangs near the drawer.

## Keeping the dot at the left end

A new app's item shows up at the left end of the menu bar, left of the dot, where only hidden items belong. `MenuBarAgent` posts `AXLayoutChanged` on its application element once per menu bar window whenever it lays out the menu bar again (an item appeared, went or changed size); subscribing on the windows delivers nothing, and what happens inside an item (a clock ticking) posts value and title changes instead. Chest waits for a burst to end, reads the menu bar, and if a shown item is left of the dot, moves the dot past it:

- It writes the dot a position one point past every position but the hidden items' (`PreferredPositions.dotPlacement`, tested), moving hidden items further left where the dot would pass them. A new item often has no position saved, even once the dot has gone; `MenuBarAgent` places it as if its position were where it is drawn, which Chest estimates from its frame.
- After 0.5 s (or `MenuBarAgent` writes the old position back as the dot goes), it switches itself off for 1.5 s and on again, so `MenuBarAgent` places the dot at its new position. The dot blinks once. If the dot never went, `MenuBarAgent` had stopped noticing changes (see above) and is restarted.
- Two tries per set of items left of the dot. An app whose item keeps going and coming back gets no position saved, so it comes back at the left end each time; a budget of three moves per app per 10 minutes (`MoveBudget`, tested) stops the dot blinking each time.
- Nothing is done while the chest is open, an item is dragged, settling or opened, or the menu bar can't be read: with the screens asleep or locked nothing is listed (Chest checks again on wake and unlock), and when items don't fit, macOS collapses the leftmost behind `«` and their frames overlap.

`MenuBarAgent` is started again by launchd when it quits, but NSWorkspace posts neither its exit nor its launch, so Chest watches the process with a dispatch source and attaches to the new one.

## Reading and opening items

`MenuBarAgent` exposes its menu bar windows over Accessibility, one per menu bar and Space. Each child of a window is a slot carrying the item's frame. An app item's slot holds an `AXApplication` element owned by the app; under it, the app's extras menu bar holds the item, an `AXMenuBarItem` with subrole `AXMenuExtra`. Neither the slot nor the application element takes `AXPress`; the menu extra does.

The app's own `AXExtrasMenuBar` (asked of the app, not `MenuBarAgent`) still holds the item while it is switched off, with its menu under it. Measured with menu, rebuilt-on-open, submenu and popover fixtures:

- Reading the menu's children makes the app update it, as it would before opening it (`menuNeedsUpdate` runs), so it is current.
- `AXPress` on an entry of the closed menu runs that entry, submenus included.
- `AXPress` on the item opens its real menu or popover where the item was last drawn, without the item coming back. Neither the item nor the opened menu can be moved (their position is not settable), and popovers are not Accessibility windows.
- Two exceptions, measured with helper fixtures: a popover item whose app started with it switched off (never drawn since, as after login) opens nothing; and a SwiftUI `MenuBarExtra` with the window style ignores `AXPress` whether switched off or not (the press succeeds and nothing opens), opening only on a real click on the drawn item. Its window sits at the pop-up menu level, 2 points below the bar.

So a drawer item opens without coming back to the menu bar: Chest reads its menu and shows a copy under the drawer icon, and pressing an entry there presses the real one. An item without a menu (a popover) is pressed where it last was; an item dropped on the chest was last next to the dot, so that is near the drawer. If within a second nothing shows (no menu hanging from the bar, and no window above normal ones of the item's app or, for a helper, of the app it belongs to, that was not on screen before the press) and neither app came to the front, Chest opens it the old way below. Counting only windows that appeared after the press lets a panel that opens away from the bar (a launcher in the middle of the screen) count, while a widget the app keeps on screen for good (Wispr Flow's Flow bar) does not; the old way's own check that the press worked does the same. There, if nothing new showed but a window of the app that was up before the press went away, the press closed what the item had open (a popover that opened late from the drawer, so the old way's press closed it): the item is pressed again, and not remembered as one that ignores a press. An item that does something on a press without showing anything (a toggle) is then pressed again: a known limit. An item that ignores the press in the menu bar too, and opens only on the click that follows, is remembered while Chest runs and opened in the menu bar from then on, without the wait. Spotlight's item belongs to `com.apple.campo` and has no extras menu bar while switched off, so Chest sends Spotlight's keyboard shortcut (`com.apple.symbolichotkeys`, entry 64, ⌘-Space by default). An app that exposes no item while switched off falls back to the old way: switch it back on, `AXPress` it (or click it with a real HID-sourced click if it ignores the press), and switch it off once its menu or window closes. Menus are found in the window list as other apps' pop-up-menu-level windows whose top edge hangs at or just below a menu bar's bottom edge (a status item's menu hangs 1 point below it; no permission needed). A window that covers a menu bar, reaching past its middle, is not anything an item opened, nor is a pop-up-menu-level window reaching more than 2 points into it a menu: utilities keep invisible, click-through overlays at high levels, and taking one for an open menu kept the chest from ever closing. A popover's arrow reaches a few points into the bar (measured: 4 points of a 30-point bar), so a window that only does that still counts as one. Nor is a window that shows nothing, below 0.05 opacity or under 4 points wide or high: MonitorControl keeps its "Gamma Activity Enforcer" on screen for good, 1 by 1 point at 0.01 opacity at the screen saver level, and taking it for MonitorControl's popover kept every item hidden left of the dot in the menu bar once the chest closed. When the chest closes, or when a click decides whether it should, nor is a window of an app hidden left of the dot whose top edge sits more than 40 points below a menu bar (a margin chosen, not measured): what an item opens hangs from the bar (a popover's arrow reaches into it, a SwiftUI window extra hangs 2 points below it), while Wispr Flow keeps its Flow bar, 120 by 72 points at level 1000, at the bottom of the active display for good, and taking it for Wispr Flow's panel kept every item hidden left of the dot in the menu bar once the chest closed (`MenuBarGeometry.hangsFromMenuBar`, tested). So a panel a hidden item opened away from the bar does not keep the items out (it is not attached to the item; that hiding the item leaves it in place was not measured), and a click in one closes the chest. An item brought back to the menu bar to open goes back after a click outside its menu and its app's windows once such a panel is up, rather than when it closes; a click in the panel itself does not count.

The window list does not always give a menu's own frame. Measured on macOS 27.2 with an external display as the main one (1920 by 1080 points), MonitorControl's and Ollama's menus were listed on screen 75 points larger on every side than the menu, their tops 44 points above the screen, while the menu itself, hanging 1 point below the bar, was listed off screen with the same owner and level; in a virtual machine the same menu was listed as itself. Taken whole, the larger window covered the menu bar, so it was neither a menu nor a popover: a click in the menu, or on its brightness slider, closed the chest, and the item was switched off under its open menu, which left it selected and unable to open again until another menu bar item was clicked. So a window with an off-screen window of the same app and level centred inside it, the same margin on every side, is taken as that one (`MenuBarGeometry.shownFrame`, tested). Nothing is guessed from the menu bar's geometry: an overlay poking above the screen with no such window inside it still covers the bar.

## Drag and drop

A global mouse monitor watches for a ⌘-mouse-down in a menu bar, reads which item is under it, and tracks the drag. The dot cannot be the drop target: `MenuBarAgent` slides items aside to make room for the dragged one, so the dot moves out from under the pointer, and dropping on it or just left of it end the same way. So once the item is known, a chest panel hangs under the dot and the dot turns into a box while the pointer is over it.

- Released on the panel, the item goes into the drawer. Released below the menu bar, `MenuBarAgent` puts the item back in the bar at the pointer's x, and Chest switches it off about 0.05 s later.
- Released anywhere else, Chest reads where the item settled. Left of the dot it is hidden there; a hidden item moved right of the dot stays shown.

Right after an item is switched off, `MenuBarAgent` can still list it where the next item slides in, so a ⌘-drag started within about a second can be read as the item that just went. When the item read is one that should be away, Chest reads the drag's own window instead: while a ⌘-drag lasts, `MenuBarAgent` draws the item in a small window that rises above the top of the screen.

Items are dragged out of the drawer with Chest's own tracking, not a dragging session: a dragging session held over the top of the screen opens Mission Control.

## Permissions

- **Accessibility**: macOS 27.3 renamed it System & App Protection Override and shows no prompt to an app without the assistive-technology entitlement; `AXIsProcessTrustedWithOptions` with the prompt only lists Chest under Recently Requested in the pane's + menu. Chest requires 27.3 or later (`LSMinimumSystemVersion`), so there is no older flow. The user adds Chest there, picks Override System Protections (Choose Apps limits Chest to the apps picked, and it reads other apps' menu extras), and accepts a red sheet listing what such an app could do. The welcome window spells out those steps and comes forward once the grant lands, since Chest has no Dock icon.
- **The two protected files**: the allow list and `MenuBarAgent`'s positions. A file the user picks in an Open panel is enough: macOS then lets Chest read and write that one file, through CFPreferences as well, and nothing else in its container. Chest opens the panel on the file's folder, with only that file enabled, and it takes effect at once, without the relaunch Full Disk Access needs. The grant outlived a relaunch, but Chest also keeps a security-scoped bookmark of each file and renews access from it at launch in case macOS forgets. Full Disk Access opens both files too, so a Chest it was granted to before keeps working.
- Grants follow the code signature's designated requirement. An ad-hoc signature's requirement is the binary's hash, which every build changes, so `scripts/package.sh` gives an ad-hoc build `designated => identifier "app.boringbar.chest"`. Measured: grants survived a rebuild with a different hash. A Developer ID signature's default requirement (identifier and team) survives rebuilds as it is.

## UI notes

- The drawer and notices are non-activating panels at the pop-up menu level: the frontmost app keeps focus, as with a menu. Their buttons accept the first click.
- `MenuBarAgent` ignores a status item button's highlight, so the dot shows its open state with its own symbol (an empty ring).
- Ctrl-C and `kill` quit Chest normally (signal handlers call `NSApp.terminate`), so items come back. A force quit or crash cannot be caught.

## Testing notes

- Synthetic clicks on menu bar items need a HID-sourced event with a click state, or `MenuBarAgent` ignores them.
- A synthetic ⌘-drag that sets the Command flag without a key-up leaves Command held; post a key-up afterwards.
- Never send Escape while a terminal is frontmost if an agent is running in it. Bring another app forward and check it is frontmost first.
- For scale, run 50 or more fixtures: the menu bar collapses what does not fit behind `«`, and the drawer wraps.
- A status-item fixture app (one copy in `/Applications`, one elsewhere) covers both kinds of `menuItemLocations`. Give fixtures a static menu, a menu rebuilt in `menuNeedsUpdate` (with a submenu, a check mark and a key equivalent), and a popover, to cover the ways a drawer item opens.
- A synthetic drag that starts where nothing takes it can grab a window's title bar instead; dragged to the top of the screen, it opens Mission Control. Check the drawer is open first.
