# Development gotchas

- **Prefer fixing FPC and OKGF in their own repositories.**
  We maintain [fpc_sr](https://github.com/pakompom/fpc_sr) and
  [okgf](https://github.com/pakompom/okgf), so fixes to those two should normally
  go into their repositories, followed by submodule pin updates here, rather
  than carrying local patches.

- **`Double` variables can still get Single-precision arithmetic.**
  [`GameOptions.inc`](source/GameOptions.inc) enables `LEGACYPC24`, which rounds
  arithmetic to a 24-bit significand even when the destination is `Double`.
  This also affects instrumentation added to game units: converting absolute
  clock readings to floating-point seconds before subtracting can erase short
  intervals. Keep timestamps and subtraction in 64-bit integer ticks or
  nanoseconds; convert only the elapsed interval for display.

- **Turning that directive off does not reset the CPU's precision mode.**
  On x86, game threads also set x87 to 24-bit precision. The setting follows the
  thread into called code, including code compiled without `LEGACYPC24`.
  For a helper needing ordinary precision, account for both settings and restore
  any floating-point environment you change.

- **`Extended` is not equally wide everywhere.**
  It is 80-bit on our x86 targets, but Double-sized on ARM64 and Wasm. Even where
  the storage matches `Double`, substituting that spelling can change evaluation
  order: the fork retains the source type for `DELPHIORDER` scheduling.

- **Stateful expressions need not run left-to-right.**
  `DELPHIORDER` changes FPC's usual scheduling independently of `LEGACYPC24`.
  Two RNG calls can exchange which operand receives which value yet finish with
  the same seed. Use explicit sequencing for new code with interacting effects;
  a matching final seed alone cannot verify the result.

- **A wider destination does not widen earlier integer arithmetic.**
  `DELPHIINTEGER32` keeps arithmetic on narrow operands at 32 bits. For new
  64-bit calculations, widen an operand before the operation. Script cells are
  also wide enough to carry pointers, while script scalar arithmetic stays 32-bit.

- **A copied `WideString` may still share its buffer.**
  Writing through `PWideChar` can alter the source string too. Detach the
  destination before raw writes; see `TVarEC.PackAnsiString` in
  [`EC_Expression.pas`](source/script/EC_Expression.pas).

## Mobile UI

The mobile UI reuses the original controls and artwork. Render resolution, UI
size and camera zoom can change independently.

`GameMobileUiEnabled` selects the layout from the Mobile UI setting; Automatic
follows the platform. `GameWindowIsMobile` identifies the Android host, so touch
input, fullscreen behavior and native overlays remain available with either UI.
Apply layout preferences during the normal interface reload, before building
controls: close callbacks must still see the mode that created their tree.

- **Window coordinates, output pixels and game coordinates are different.**
  SDL reports window points; rendering uses physical pixels; game layout uses
  logical coordinates. `GameWindow.TGamePresentation` calculates the output
  rectangle and input conversions from the same display measurements. Android
  density defines the size of a dp; it is not the screen's measured PPI.
  `GetGameMobileUiScale` converts a desired dp size to game-screen units.

- **Scaling a control also scales its position.**
  `AbsolutePosition` and `HitTestBounds` store unscaled coordinates. The effective
  display scale multiplies both the absolute origin and the dimensions.
  Use `GI_Main.PlaceControlAtScreen` to set a rendered position and effective
  scale, or `ScaledChildPosition` to anchor a child to a moving parent. Assign
  `DisplayScale` directly only for a scale relative to the parent. Camera zoom
  uses the world's child scale so it does not resize the HUD or dialogs.

- **Drawing and input must use the same conversions.**
  Despite its name, `ScreenToLogicalPoint` accepts game-screen coordinates, not
  physical pixels. For visibility checks in scaled controls, use
  `ControlViewportBounds` and `ControlIntersectsViewport` rather than comparing
  unscaled bounds with the screen dimensions.

- **Preparing a control tree is not the same as resizing it.**
  Replacing artwork, reparenting controls and changing inventory cells happen
  once per loaded tree. Keep those steps separate from positioning controls or
  refreshing their text. Share layout measurements through `GI_LayoutMetrics`;
  keep artwork cut positions with the relevant skin. Preserve the original
  corners, bevels and distinctive shapes when composing larger panels.

- **A touch gesture has one owner.**
  Controls declare whether they accept taps, held actions, dragging or scrolling.
  The recognizer sends touch and drag messages before synthesizing mouse taps.
  A tap activates its original eligible target on release. Scrolling or cancelling
  must not activate a different row under the finger. Inventory and slider drags
  keep their own behavior. Inspection selection is separate from gesture ownership.

- **Callbacks and screen changes can invalidate control references.**
  The control tree owns its children; references held by screens and helpers are
  borrowed and become invalid on a rebuild. A callback can open a dialog or
  destroy a control, so check references before using them again. Modal transitions
  cancel held actions and discard pending releases to prevent click-through.

- **Scrollable tooltips must survive leaving their source icon.**
  Hover updates and hide timers use `KeepMobileTooltipVisible` before replacing
  or hiding a description. Icon-leave callbacks use `DeferMobileTooltipLeave`.
  This keeps the tooltip open while the pointer is inside or it owns a scroll
  gesture, even if that drag leaves the frame. It dismisses normally afterward;
  explicit screen or gameplay dismissals still apply. The deferred timer belongs
  to the tooltip body and is cancelled when that body is deactivated or destroyed.

- **Android views and game controls live on different threads.**
  Java views and the keyboard belong to the Java UI thread. SDL events pass input
  and configuration changes to the game thread, which owns game controls,
  rendering and SDL hint updates. Native desktop previews can check layout and
  input routing, but do not reproduce Android's keyboard, activity lifecycle,
  cutouts or graphics driver.

## Diagnostics and exceptions

Keep the original exception's type, message and stack, adding context about the
operation, resource or script involved. Use `AddGameExceptionContext` followed by
bare `raise` to propagate it. Leave cancellation and other control-flow exceptions
alone. Log when recovering or reporting the final failure, rather than at every
rethrow; cleanup failures must not replace the original error.

Use `LogGameMessage` for complete Unicode records with a severity and subsystem.
Debug is for routine progress, info for meaningful game events and script `SFT`
output, warning for recoverable problems, and error for failed operations. Decode
native UTF-8 before logging. `GameSDLDiagnostics` captures SDL errors immediately,
including the operation that failed.

Workers and C callbacks need a report that survives the exception handler.
Capture `TGameExceptionReport` inside that handler, before cleanup. Clone it for
each additional owner; free it unless ownership passes to `EGameDiagnosticException`.
Clones retain the original failure and share its logging identity. Workers log
terminal failures where they occur. C callbacks return an error after capture;
raise only after returning to Pascal, never through C.

## ShuMercs and Rise of the Protectorate

New games with the original mod files and `ProtectorateMapDll` enabled
work through generation, the opening turns, saving, reloading and takeoff.
**Campaign support is incomplete.** In particular, the player HQ can
activate the faction simulation, which still requires additional engine
hooks. Keep a backup of any existing campaign before testing.

Both integrations default to enabled. In the user profile's `CFG.TXT`,
set `ProtectorateCompatibility=No` to disable the Ranks and Prot libraries
or `ShuMercsCompatibility=No` to disable Renovation. Restart the game
after editing. Removing the lines restores the defaults. The switches
control native imports independently of the mod list. Disable dependent
mods as well when playing with compatibility off. A request for a disabled
library produces an explicit error. The build flag
`-dDISABLE_SHUMERCS_NATIVE` omits both integrations.

### Import handling

The FPC host resolves `ImportedFunction(library, function)` against the
`Data.ScriptLibs` declarations in the merged configuration. A declaration can
alias an export and specify its types. The host stores the script-visible
library and alias as text and uses a registry slot at runtime. The dispatcher
converts script values into callback arguments, keeping object handles at
pointer width. This path never calls the operating system's DLL loader.
Set `SR_LOG_LEVEL=debug` to log individual bindings under `script-import`.

The mod binds many exports in advance, including functions called only
after founding a faction. `ProtectorateNative.RegisterExports` lists
audited signatures for these deferred imports. The registry validates
types and preserves the script alias when saving. At the first deferred
binding per library the log reports partial support. An actual call to
one of these entries raises `EScriptImportError` with its name before
producing a result. Unknown imports and signature mismatches still fail
during binding. Optional save rebinding keeps the identity for diagnostics.

### DLL versions and native implementations

See the [export inventory](docs/shumercs-exports.md) for each name.
The mod archive and installed `Rangers.exe` have identical SHA-256
`041e2e4eef742d75e7eb42b48757e6e537c630200976223b59151d88f3e81215`.
Its PE timestamp and image size match the DLL probe. No separate
pristine executable was identified for a binary diff. The native
implementations follow the scripts, PE disassembly and FPC data model.
No Windows image is executed by the port. In particular the original
star and ship fields correspond to `TStar.Status.CustomFaction`,
`TShip.CurrentStanding` and `TScriptShip.StateText`. The FPC host
exposes the script's `StarHostileFaction` query directly.

The audited Windows files are PE32 DLLs for i386. All three import
`KERNEL32.dll` and `OLEAUT32.dll`. The former supplies process/module and
memory protection functions, and the latter supplies BSTR allocation and
cleanup. Renovation also imports virtual memory queries and allocation and
file I/O. The parameterized exports examined use the x86 caller-cleaned stack
convention (cdecl), with integer and pointer results in EAX. The Ranks DLL
also publishes eleven decorated `_Name@0` aliases for zero-argument entry
points. Those aliases share the same addresses as the undecorated exports.
The DLLs use original Delphi object layouts and target addresses in the
original executable. An x86 instruction translator or Windows API layer alone
would leave those game interfaces incompatible with the FPC executable.

**`ShuMercsHQ_Ranks.dll`** (SHA-256
`51e3370e6304d3c5099dc9dae2ff019aab46e156c4ec8ec8f71e8b0563c2f8d8`)
has these 20 undecorated exports.

- Ported in Pascal are `ProtRanksSet`, `ProtRanksRemove`, `ProtRanksClear`,
  `ProtRanksCount`, `ProtRanksVersion`, `ProtFactionVersion`,
  `ProtRanksInit`, `ProtRanksImages`, `ProtPlayerEmblem`,
  `ProtWarBarInit`, `ProtWarBarShow` and its alias `ProtWarBar`.
  The rank table holds 512 IDs, clamps ranks to 0–8 and supports updates and
  removal. The rank table and UI state are reset when a galaxy is destroyed.
- `ProtectorateFaction.pas` handles the other eight names, including a
  partial implementation of `ProtFactionInit`. Hook bits 1 and 2 select
  ship and planet diplomacy. Bit 128 uses `TStar.GetControlPresence`.
  The separate `ProtX28` entry affects planet spawning and garrisons.
  The Ranks image has **ten** hook bits, some overlapping with X28.
  The script expects 1023 for full support. Returning the partial mask
  can trigger the mod's warning. `ProtFactionChained` reports zero
  chained Windows detours on a native build.
- `ProtFactionWar` derives war from the exact hostile faction name on a
  star, a ship with custom standing or the registered command ship.
  `SubFactionProtectorate*` alone does not imply war. Refresh rescans
  within a day. Count packs allies in the upper word and Coalition
  ships in the lower word. Presence also tracks pirates, Dominators,
  other custom factions, the player's party and business centers.
  HQ and guest handles are weak references checked against IDs.
  The mod script owns the durable state and must restore these bindings.
  Native queries do not rewrite ship standing or mutate save layouts.

`ProtRanksInit` at RVA `$1670` scans the Windows executable for four rank
text routines and the rank-point query, then uses `VirtualProtect` and
`FlushInstructionCache` to install jumps. Its image setup at RVA `$1B40`
also redirects rank lookup and image resource selection in the ship and
rating views. FPC does these lookups in `TNormalShip`, `TfShip2` and
`TfRating2`, using the existing `RankProtectorate` strings and
`2PtRank1` through `2PtRank9` assets. Image initialization reports success
only when both sets of nine resources are available. The war bar uses the
mod's controls and passes the script's clamped progress to the rendering
thread. The emblem override applies to the visual ship badge.

**`ShuMercs_Renovation.dll`** (SHA-256
`343b4bbf8f60230558c7e4741fe12e48b9a97be11d3bb35561a4542e45c19ac8`)
has 38 named exports in the tested revision.

- `RenStarDays`, `RenDropHas` and `RenDropTake` read the saved days since
  a visit and check or extract guaranteed death drops. Extraction leaves
  the item alive for the caller.
- `RenTypeShow` overrides the player's title and character name.
  `RenPlanetFloor` sets a minimum player relation of 30 on one planet.
- `RenHQGuard` keeps NPCs out of mercenary HQs and adjusts the trade
  reserve of rangers carrying protected kits. `RenCanDock` queries the
  player's permissions through `TRuins.CanDock`.
- `RenKit` supplies ownership labels for equipment flags 41–43 and
  permits storage at the corresponding organization's HQ. `RenSquad`
  and `RenEmployer` restore ship labels and squad membership.
- `RenLoadReset` clears transient title, planet, squad and employer
  state. Installed rules and kit labels persist until galaxy teardown.
  The original checks and restores Delphi UI objects in memory. The port
  reads current native state at each UI update.

- `RenSab` and `RenSabOpen` support 32 timed station shutdowns, an
  optional per-station label and a player-only entry exception. The
  EXE station virtual at `$68E3BC` selects targets. Its fallback at
  `$6B9430` clears targets. FPC clears them and returns before normal
  targeting. The script sets NoLanding and replays RenSabData on load.
  Expiry reopens the station. The caption uses the FPC map label.
- `RenWatch` calls the mod's arrival and day handlers once per turn
  through the script interpreter. The EXE uses rank actions 54 and 55.
  Those ordinal values are shared with unrelated FPC actions, so only
  the original mod callbacks are invoked. `RenSpy` checks distance,
  system and hyperspace during movement and latches a disconnect until
  the script reads it. Its int token is compared against live galaxy
  ships, with explicit failure on ambiguity.
- `RenBuyDrop` registers up to eight procurement requests by ship ID.
  A player kill consumes one request. The exact inventory ID takes
  priority, followed by an unprotected item of the requested type and
  level. `TNormalShip.ProcessShipKill` dispatches the selected item
  through `DropItemIntoStar`. Load reset clears the table before the
  script replays it. Tests cover replacement, limits and selection.
  A live procurement contract and its loot animation remain unverified.
- `RenReloc` remembers the moving HQ and uses the station departure
  and jump movie paths when the player is aboard. The script schedules
  the teleport. Travel from other screens is unverified.

The interpreter tests cover sabotage targeting, admission and expiry,
a reset and replay, relocation registration, and an interrupted spy
link at 201 units. Full service contracts, dialogue and callbacks with
active missions still need in-game tests. Remaining missing imports
include service discounts, prison bail, RenDocsWindow and RenOp.

**`ShuMercsHQ_Prot.dll`** (SHA-256
`00373d8c3cb446cd515afc0d19994bd72bfe6787776148d25d4f8bc92c0f462a`)
has 184 named exports. The DLL reports map API version 25.
`ProtExeOk` returns the probe's no-PE result on the native Linux and
Android hosts. There is no Windows code loading or address patching.

`source/mods/ProtectorateNative.pas` implements the startup and early
load paths of `ProtCondSync`, `g_ProtOnLoad` and related script functions.
These include alternative localization keys, territory membership and
reset, radio filters, economic news, mercenary relations and kill rules,
bounty text, module faction labels, self-follow prevention and an HQ
docking callback. `StarHostileFaction` reads the system's custom faction
after validating its handle. The score badge applies to the current
in-memory entry. The save and high-score formats are unchanged.

### Territory and battle resolution

In peaceful territory mode the star name uses the map key supplied by
`ProtTerrName` only on claimed Coalition stars without a custom owner.
The EXE uses a temporary display field. The FPC renderer reads the key
without modifying the saved star. Only the galaxy name path is covered,
so `ProtMapInit` reports bit 0. The two other display sites are outstanding.
`ProtTypeSet/Clear` track up to 64 ship IDs for the KC, Head and War titles.
Long names and short station captions consult this table.

`ProtStarHolders` reports competing factions and blocking stations,
including licensed stations and the peacetime rule from `ProtNstMode`.
`ProtStRelFix` restores the race-based minimum toward the player on
eligible stations in claimed systems, excluding active enemies.
The station-construction redirect, all station aliases and future
relation changes outside the sync call are not verified. `ProtWbAtk`
restores and queries the 0–2 counter. Automatic targeting and counter
changes on the EXE's attack selection path are outstanding.

`ProtKill` now supports actions 0–6. The original script remains
responsible for making a star part of the Protectorate. When the engine
liberates a system, the decision uses the previous controlling faction,
the player's contribution, Coalition kills, the HQ sector limit and
station veto. Results last through the following turn. A lost pirate
contest resets player-side kill counts and temporarily drops a competing
custom claim when only pirates remain. The native caches are bounded
and transient. After load the script restores the sector filter and
territory and the engine can read saved per-ship counters. The second
non-player field cleared by the DLL at offset `$3B0` is not mapped.

`TestTerritory` drives the actual `TStar.UpdateControlFaction` with a
Dominator-owned world and checks a liberation, an equal contribution,
a sector mismatch, result expiry, pirate contest and reset. It also
checks that giving up territory removes its color, the station relation
floor, the enemy exception, and station type changes. These are engine
scenarios using the interpreter, not a playthrough of the scripted war.

### Campaign events

`ProtectorateCampaign.pas` applies the news and award bits separately.
The current filters cover promotion notices, kill awards and failed quests.
The mode for operatives protects the three career titles from normal
replacement. The mod can assign an eminent operative, compare packed
script counters against a threshold and lead, and promote operatives.
The save manager and header use the Protectorate race key while the
save emblem is active. State is rebuilt by mod callbacks on load.

These are partial implementations. The counts from news and title
initialization reflect the covered FPC sites. Other news, rewards and
operative AI sites in the EXE have not been matched. `ProtOpParam`
tracks the two probes and stores the 22 values. Fleet recruitment uses
indices 9 through 12. Other AI uses are outstanding. The tests exercise agent selection and
replacement, reward filters, the emblem toggle and the probes.

`ProtOwnBadge` supports the HQ battleship module ID in addition to
the seven series IDs. The hull model fallback is not implemented.
`ProtDropBoxOn` covers graph lookup and queued drops. The signature
in fractional item coordinates, derived from the item ID, survives the
existing position format. Four other EXE drop sites remain unmatched.
`ProtGhostFix` restores orphaned home warriors to the planet unless
they are in space, in transit or in an active group. Tests cover the
signature at both endpoints and repeated garrison reconciliation.

### Changing sides

The original HQ script calls `ProtSideSwitch` when the player turns
against the Coalition. The five related imports now use the player
record and the dialog override list. `ProtQuestsFail` makes timed
defence missions fail like planet quests and passes expired jobs to
`TRanger.ProcessQuestTimersAndOutcomes`. `ProtProgOff` cancels reward
stocks and restarts the Dominator reward counters. `ProtInvestOff`
updates only the specified projects. `ProtClanLeave` clears actual clan
membership. `ProtRCWinBlock` removes queued DialogRCWin overrides and
filters future ones while the block is active.

Tests cover the project mask, negative and positive reward stocks,
repeated revocation, the dialog prefix and an empty quest list. Failure
notifications and consequences for each live quest type need an in-game
test. A scripted war on a copy of Voyager reached the subsequent
civilian sweep.

### Garrisons, combat and treaties

`ProtectorateArmy.pas` implements the eleven army imports and
`ProtFrontDist`. A fresh plan uses the claimed systems, sorted distances
(excluding sector 20), inhabited planet sizes, mobilization level and
defender limits. It prioritizes empty garrisons and the front. The script
selects transfers, updates the counts and can return a stray warrior to
its home. The plan is scratch data, rebuilt from the galaxy.

`ProtShipStrength` and `ProtStarStrength` use current ship strength
relative to the average ranger, half-up rounding and the DLL limits
of 300000 per ship and 1000000000 per system. The latter counts parked
warriors separately from ships in space. Tests cover a docked defender,
a protected planet, hyperspace, faction filtering and the per-ship cap.

`ProtGroupInfo` reports ordinary Coalition routes separately. On peace,
`ProtTruceSweep` disbands opposing offensives and clears mutual enemy
references, with separate Coalition and pirate filters. It reports 1000
per disbanded group plus the number of targets cleared. Tests cover a
two-system plan, distance and mobilization, a direct attack and mutual
targeting, including the effect of choosing the wrong treaty partner.

`ProtFire` records distinct allied targets at the two ship hit sites.
The initial read after load requests the script's fallback scan.
`ProtHullInit` and `ProtHullKind` resolve the seven series by system name
and affect random hull selection. The other shipyard and shop paths
have not been verified against the DLL.

The space background in `TfRuinsTalk` honors `ProtSpaceWin` for the
exact station key `ProtScience`. The station filter is tested. The
timing of the first call relative to opening the screen and the image
on a device still need verification.

`ProtDom` queries and transfers a Dominion station's registered home
in `TStar.Dominion`. The script handles physical movement. The original
declaration returns an int even when action 2 returns a star pointer.
For callbacks supplying a dword in an int result, the dispatcher now
uses normal script assignment to retain native object handles. Tests
cover status codes, occupancy and assignment to a dword variable.
The save format already resolves Dominion by ship ID.

### Fleet strength for diplomacy and offensives

`ProtPwBegin`, `ProtPwAdd`, `ProtPwClear`, `ProtPwAddTo`,
`ProtPwChance`, `ProtPwUnits`, `ProtPwInfo`, `ProtPwStar` and
`ProtPwRatio` share the two force totals and defence bonus. Star
selection uses a faction mask. The simulation uses the FPC attack,
defence and repair functions, average range weighted by attack and mean
speed. The chance is in thousandths. Relative advantage is bounded to
0.75–1.33. An empty opposing force gives 1000 if the player has strength.
The FPC implementation uses Sqrt in place of the DLL's iterative square
root. For missing hulls it uses the cached strength where available.

Synthetic tests cover ratios, masks, bonus saturation, speed, range,
slot counts, and independent local queries. In the instrumented Voyager
run the original `ProtDipOurStrength` returned 33 after integer conversion
at 9795. `ProtDipBorderStrength(0)` found no border ships. A matching
Windows run and the automatic AI decision remain unverified.

### Civilian evacuation

`ProtCivStray` finds unscripted transports whose inhabited home is in
the player's territory. `ProtCivAway` reassigns the nearest eligible home
and updates both population counters. `ProtCivGuest` instead looks for
visiting transports threatening the faction or attempting to land.
`ProtCivClear` clears an order and `ProtCivKick` orders departure. The
script handles grounded ships separately. Tests use FPC movement paths,
a protected ship, a marked planet, home reassignment and a jump order.

### Civilian fleet

`ProtFleetAdopt` selects a local transport outside the player's view.
`ProtFleetPick` uses the planet cursor, fleet and home limits, sector
exclusion and an independent xorshift32 generator. Its time seed can
differ between platforms. `ProtFleetShopDaily` removes expired stock
marked in the position field. `ProtFleetInit` reports three integrated
call sites, two in `TTransport.NextDayLogic` and one in
`TWarrior.ReassignFlagshipHomePlanet`. Unassigned explorers avoid
combat. Liners and transports defend against pursuers. Script orders
take precedence. Tests cover eligibility, visibility, quotas, marked
orders, expiry, and other mods' transports.

The fleet port remains partial. The DLL also controls progression,
market supply, exploration, service at planets and custom routes.
Creating and marking the special shop inventory, the other EXE hooks
and long-term economic parity remain unverified. No campaign test so
far establishes that every optional fleet setting works.

### Military ships and mercenaries

`ProtMercPick` excludes the player, Protectorate ships, grounded ships
and ships in transit. It checks script state and revolt group first,
then war flags and standing. Hostile ships take priority over rangers
and stations. Distance breaks ties. The return uses a pointer-width
script value despite the declared int result, as for `ProtDom`.
Tests distinguish Coalition and pirate wars, Dominators and a business
center. The complete revolt storyline has not been played through.

`ProtFlagRehomed` starts at -2. Fleet initialization snapshots up to 64
warriors per marked planet before reassigning unscripted flagships and
reconciling home lists. It counts reassignment attempts. Scripted
Protectorate ships keep their homes. The EXE call at `$60F6D4` maps to
`SF_BuyBigWarrior`. After the first `ProtBigOwn` call, ordinary purchases
from marked worlds look outside Protectorate systems, preferring the
same constellation. The script can request a local purchase instead.
Tests exercise both choices. Exact installation timing in the DLL and
long-term distribution of flagships remain unverified.

### Offensive groups

`ProtectorateOffensive.pas` maps `ProtOffNew`, `ProtOffAdd`, `ProtOffStart`,
`ProtOffShips` and `ProtOffCount` to `TGroup`. The script gets a temporary
integer token, never a truncated pointer. After starting, the existing
saved seed tag `$50524F54`, ship IDs and four route orders identify each
offensive. A negative wait requests a direct attack. A negative target ID
cancels groups heading there. The three low `ProtOffInit` bits correspond
to suppressing the Coalition announcement and keeping both group quotas
independent. Other DLL hooks, including the control-transfer intercept,
remain unreported. These rules activate after the script calls the import.

Tests exercise war/peace refresh, guest diplomacy, changes of star owner,
presence and counts, and an attack saved and loaded through
`TGroup.Save/Load/ResolveLoadedReferences`. This verifies the route,
membership and cancellation independently of campaign progression.

The scripts test `ProtReady()` using the size of `PlayerHQMainArray`
(at least 12 sections) and `ProtPWState <> 2`. When this becomes true,
`ProtDaily` can enter `ProtFactionSync`. This needs the Ranks and `ProtX28` hooks described above. In particular, a
constant success mask would leave faction war, star ownership and ship
interaction rules inconsistent with the script. Further campaign paths
also need military orders, operative management and map rendering.
The current list of deferred imports is in `RegisterExports`.

### Verification

Build a Linux x86-64 release, then run
`python3 tests/run_native_script_imports.py`. The tests use the real
interpreter with synthetic `ScriptLibs` declarations, without game assets.
For an end-to-end check use a separate user profile with the original
game data and active mod list, including ShuMercs, ShuMercsHQ and Rise
of the Protectorate. Leave the mod files and DLL options unchanged.

1. Start a new game. Check for the three built-in library paths in
   `rangers-fpc.log`, generation reaching turn 301 and the government
   screen opening.
2. Advance three turns, save with F5 and restart. Load the quicksave,
   open the hangar, take off and advance in space. Check the seed and
   turn in the save log and look for script errors.
3. Separately test an existing HQ save and a save without mods.
   Verify that the latter still jumps to another star and resaves with
   the compatibility option both enabled and disabled.

Linux verification used a separate profile and the unchanged mod tree.
Two 128-mod games (seeds 451382919 and 1210343176) reached turn 304,
reloaded the quicksave and reached the star map and turn 306. The Voyager HQ save
(seed 1576333282, format 167) took off at turn 9770. After a restart
the turn 9772 TurnSave loaded, and F5 produced a turn 9779 quicksave.
A second restart loaded that save and reached turn 9792. Neither the
original save nor the scripts needed editing. This exercises the
`ProtReady` branch of `g_ProtOnLoad`. It does not establish late-game
parity. The unmodded jump and resave also passed (309 to 312).
To repeat the controlled scenario after a Linux release build, run
`python3 tests/build_protectorate_probe.py`. It compiles a temporary
copy of aPlayer.pas and creates `.local/protectorate-probe/RangersProbe`.
Use a disposable game and user profile. This test deliberately changes
the campaign and the game will autosave. Run that binary with
`SR_PROBE_VOYAGER=1` and a copy of Voyager at 9792, seed 1576333282,
in system 42 before activation. Advance through turn 9799 and inspect
standard output for seven PROBE turn lines. To test restoration, keep
a separate copy of TurnSave.sav at 9794, restart and advance from it.
The fixture raises an error on unexpected mode, war, ownership or count.
Only the isolated binary contains the fixture.

A separate instrumented Linux build used a copy of Voyager at 9792.
It called the original HQ script via the interpreter, in the turn thread.
At 9793 `ProtFactionActivate(1)` and `ProtStarMakeOurs` added system 42.
At 9794 `ProtDipCoalWar("Refuse")` changed mode 1 to 2 and the star's
custom faction to Protectorate. After restarting with the 9794 TurnSave,
the first turn still reported war, one territory and the same faction.
`ProtDipCoalPeace(0)` at 9796 returned to mode 1 and cleared the hostile
faction while retaining the territory. The game quicksaved at 9799 both
with and without a restart. The test bypassed the story prerequisites
by calling script functions. It does not verify the full quest line.
A further restart from the war save tested `ProtStarDrop(star, 0)`
on turn 9797 after peace. It returned 1. The territory count stayed
at zero on turns 9797–9799. An ordinary release build also loaded the
9794 war save and wrote turn saves at 9796 and 9798 without errors.

Running profiles concurrently can produce a save-sync port warning.

## Formatting

Pascal source uses [pasfmt](https://github.com/integrated-application-development/pasfmt)
with `pasfmt.toml` and a 140-column limit. `tools/format.py` also uses clang-format, Ruff,
cmake-format, and xmllint.

```sh
./tools/format.py
./tools/format.py --check
```
