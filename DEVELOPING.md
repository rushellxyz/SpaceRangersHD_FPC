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

## ShuMercs native script imports

The FPC host resolves `ImportedFunction(library, function)` against the
`Data.ScriptLibs` declarations in the merged configuration. A declaration can
alias an export and specify its types. The host stores the script-visible
library and alias as text and uses a registry slot at runtime. The dispatcher
converts script values into callback arguments, keeping object handles at
pointer width. This path never calls the operating system's DLL loader.
Set `SR_LOG_LEVEL=debug` to log individual bindings under `script-import`.

The audited Windows files are PE32 DLLs for i386. Both import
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
- Still require a port are `ProtFactionInit`, `ProtFactionRefresh`, `ProtFactionChained`,
  `ProtFactionWar`, `ProtStarPresence`, `ProtStarCount`, `ProtKCSet`,
  and `ProtGuestSet`. `ProtFactionInit` installs eight independently
  tracked hooks. Its wrappers refresh effective war state and influence how
  the engine handles faction presence and ship interactions. The script
  combines this mask with hooks from `ProtX28` and expects 1023.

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
`e6b825be084dd5db1ba8aadc3a7b28a083ffd16a48b9b971d9ee6e6b79306001`)
has 37 exports.

- Ported in Pascal are `RenStarDays`, `RenDropHas`, `RenDropTake`,
  `RenTypeShow`, `RenPlanetFloor` and `RenLoadReset`. The first three
  read the saved days-since-visit field and check or extract an item from a
  ship's guaranteed death drops. Extraction leaves the object alive for the
  caller to move or free. The title override uses the existing ship type,
  full-name and character-name methods. The relation floor keeps the
  player's effective relation at 30 or above on the selected planet.
- Still require a port are `RenBail`, `RenBdTest`, `RenBuyDrop`, `RenCargoTest`,
  `RenDllOn`, `RenDllTest`, `RenDocsWindow`, `RenEmbTest`, `RenEmployer`,
  `RenEmployerTest`, `RenHQGuard`, `RenHQTest`, `RenHopeTest`, `RenHqlTest`,
  `RenKit`, `RenLibTest`, `RenMusTest`, `RenOp`,
  `RenPwTest`, `RenReloc`, `RenRelocTest`, `RenSab`,
  `RenSabOpen`, `RenSabTest`, `RenSpy`, `RenSpyTest`, `RenSquad`,
  `RenSquadTest`, `RenTypeTest`, `RenWatch` and `RenWatchTest`.

`RenLoadReset` at RVA `$D4B0` clears transient fields used by multiple
features and calls an internal routine at RVA `$D5B0`. That routine checks
tracked Delphi UI objects with `VirtualQuery`, calls into their control
handlers to restore state and clears its list. The native reset clears the
ported title and planet selection, retaining their installed status. The
other features must extend the native reset as their state and UI paths are
ported. `RenHQGuard` installs more than a docking check. It installs or
shares several patches, including the station permission and faction
paths and the sabotage-related hook setup. The mod calls it on turn 1
and ignores the returned capability bits. A partial docking implementation
would therefore allow play with missing HQ behavior.

**`ShuMercsHQ_Prot.dll`** (SHA-256
`54f0beb274ffb84ae05dabc58bd90cd852fb668807d8b31cd065dd8d2d29cd45`)
is a separate PE32 i386 DLL with 183 named exports and the same system DLL
dependencies. `ProtectorateMapDll` is enabled in the audited configuration.
The initial script has a block of imports for this DLL, and the load-time
`ProtLibLink` imports it when that setting is enabled. It handles more
than map display. The script also relies on it for territory, military
orders, faction diplomacy, operatives, news, save emblems and campaign
endings. Some of these calls, including alternate text and campaign
event controls, are made directly by `ProtCondSync`. The remaining
integration needs ports in the corresponding gameplay systems.

Required imports with no registered implementation raise
`EScriptImportError`. Optional save rebinding logs the failure and keeps
the import identity so that an attempted call can report it. Linux
reproduction with the original mod files still stops at `ProtFactionInit`
when loading the Voyager HQ save and at `RenHQGuard` when advancing the
first turn of generation with both mods enabled.

After a Linux x86-64 release build, run
`python3 tests/run_native_script_imports.py`. The integration tests use
synthetic `ScriptLibs` declarations in the real script interpreter and
require no asset files or DLLs.

## Formatting

Pascal source uses [pasfmt](https://github.com/integrated-application-development/pasfmt)
with `pasfmt.toml` and a 140-column limit. `tools/format.py` also uses clang-format, Ruff,
cmake-format, and xmllint.

```sh
./tools/format.py
./tools/format.py --check
```
