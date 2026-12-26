# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Blizzard UI source

Blizzard's UI source is at C:\dev\wow-ui-source. Search it to verify any API, event or mixin before using it. That clone is the `live` (retail) branch; for WoW Forever use C:\dev\wow-ui-source-forever (`forever` branch) instead.

## Project Overview

**Avatar Continued** displays the player's character model on screen as a decorative UI element. It revives the 8.0-era Avatar addon for WoW 12.1, with the original author's permission, so parts of it are old code patched forward: expect to verify anything API-related rather than trust it.

- **Interface**: 120100. **SavedVariables**: `AvatarDB` (AceDB profiles, plus `char.outfitPreview`)
- **Addon name** comes from the folder (`Avatar`): `core.lua` does `NewAddon(addon_name)` and `_G[addon_name] = Addon`. The folder name is load-bearing; `.pkgmeta`'s `package-as: Avatar` keeps it.
- **Libraries** (vendored in `libs/`): LibStub, CallbackHandler-1.0, AceAddon-3.0, AceDB-3.0, AceEvent-3.0. Nothing else is used. Do not add AceHook/AceGUI/AceConfig back "just in case": an old copy of a shared library that loads first sets the version for every addon.
- **Verify APIs against Blizzard's source**, `Gethe/wow-ui-source`, and check the branch first (`live` was 12.1.0 build 69814 when this was last audited, 2026-09-14). The addon was fully audited against it then.

## Files

| File | Purpose |
|------|---------|
| `core.lua` | Addon object, DB defaults, model setup (`SetupModel`/`CaptureBaseline`/`ApplyAppearance`), visibility, lighting, per-race positioning and camera zoom, animation, the undress-aura check |
| `events.lua` | Event handlers, and the player-only `playerAuraWatcher` frame (registered in `OnEnable`) |
| `options.lua` | Profile popups and helpers, frame lock/unlock/save, the `/avatar` console handler |
| `settings.lua` | The settings window (custom three-column dialog with a live preview model) and the Options > AddOns launcher page |
| `settings.xml` | Templates for the settings window: category buttons, preview frame (inherits `BackdropTemplate`) |
| `AvatarFrame.xml` | `AvatarModelFrame` (DressUpModel) and `AvatarInstructionsFrame` (unlock overlay) |
| `dressingroom.lua` | The Dressing Room settings page (V1.14): browse and try on any appearance or set, save "looks". Loaded after `settings.xml`; `settings.lua` calls its `BuildDressingRoom` and `SetDressingRoomActive` at runtime |
| `welcome.lua` | First-run greeting and the once-per-update release notes (`RELEASE_NOTES`, `/avatar notes`). Ported from SquizzFrames/Squizzumables. New install vs upgrade comes from `Addon.hadSavedVariables`, snapshotted as the FIRST line of `OnInitialize`: WoW runs an addon's files before loading its SavedVariables (so a file-load check always sees nil), and `AceDB:New` creates `AvatarDB` right after (so a later check always sees a table). Stores `lastSeenVersion` on the `AvatarDB` root, outside profiles |

## How the model is dressed (read before touching appearance code)

- **`SetUnit("player")` runs exactly once per model widget.** Repeating it, or mixing it with `Dress()`/`TryOn()`, corrupts face geosets on some races (Vulpera). Setup is gated on `IsUnitModelReadyForUI("player")` and retried from `UNIT_MODEL_CHANGED`/`OnShow`, not timers.
- **Appearance is applied declaratively.** `CaptureBaseline` snapshots the model's `GetItemTransmogInfoList()` right after setup (deep-copied: the list holds live objects). `ApplyAppearance` then writes every slot with `SetItemTransmogInfo` or `UndressSlot`, from either that baseline or a saved outfit (`C_TransmogCollection.GetCustomSetItemTransmogInfoList`).
- **`SetKeepModelOnHide(true)`** on both models: without it the client discards the model when UIParent hides (ElvUI's AFK screen) and reloads it through the geoset-corrupting path.
- **Dressing a model fires `OnModelLoaded` synchronously.** `AvatarModelFrame_OnModelLoaded` has a `_modelLoadedBusy` guard, reset under pcall. The preview model's handler has NO guard, so it must never call anything that re-dresses (`RefreshEquipmentOnModel`). That would be an infinite loop, surfacing as a C stack overflow.
- **`OnAnimFinished` restarts the animation on the next frame**, never inside the handler, for the same reason.
- **Model alpha does not survive every rebuild.** Every path that changes the model re-applies `SetModelAlpha` straight afterwards, yet the avatar intermittently came back at full opacity with no pinnable trigger (V1.10): a piece that finishes loading later can reset it with no `OnModelLoaded` to answer. `AlphaWatch` (a 1s `OnUpdate` hooked in `AvatarModelFrame_OnLoad`) re-asserts the configured alpha while shown and below 1 — unconditionally, since `GetModelAlpha` may keep reporting the stored value after the reset. The nested `OnModelLoaded` also applies alpha before its re-entrancy bail. User-confirmed holding; if it ever recurs, the watch was a symptom fix, not the cause.

## Animations and reactions (V1.11)

- **Animations are AnimationData ids, never emote tokens.** `SetAnimation` takes a number; there is no by-name lookup, which is why "cheer" typed into anything does nothing. `ANIMATION_OPTIONS` in `settings.lua` is the one list (pose menu, and the reaction menus via `REACTION_OPTIONS`, which adds None `-1` and Death `1`). The emotes follow the AnimationData table that 60 (EmoteTalk) and 69 (EmoteDance) come from: Bow 66, Wave 67, Cheer 68, Laugh 70, Rude 73, Roar 74, Kiss 76, Cry 77, Chicken 78, Beg 79, Applaud 80, Shout 81, Flex 82, Shy 83, Point 84, Sit 97 (SitGround loop), Lie Down 100 (Sleep loop), Salute 113, Kneel 115 (KneelLoop). All user-confirmed in game 2026-09-29. "Spell Cast" is 48 by user test, not the table's 32 -- leave it. `/avatar anim <id>` tries any id; a model lacking one just stands still.
- **Reactions** (`profile.reactions`, `Addon:React(event)` -> `PlayReaction`): keystone/achievement default 69, levelUp 48, death 1 then held on Dead (6) by `_deadHold` until `EndDeathReaction`. A reaction token guards stale `OnAnimFinished` callbacks, and a 6s timer ends one the model cannot play (it may never report finishing).

- **Bloodlust reaction** (V1.17, `reactions.lust`, default 69): `Addon:CheckLust` runs on every player `UNIT_AURA` and on `LOADING_SCREEN_DISABLED`. It watches the Sated-family DEBUFFS (`LUST_DEBUFFS` in `core.lua`), not the lust buffs, because those debuffs are NeverSecret and stay readable in combat. `LustDebuffUp` deliberately does NOT use `PlayerHasAura`, which gives up whenever auras are secret. It starts only on a KNOWN false -> true change, so a `/reload` while Sated never replays it. While it runs, `_lustAnim` is the pose (`Addon:CurrentPose()`, read by `ApplyAnimation` and its restart), so model refreshes and one-off reactions return to it. Death still wins through `_deadHold`. It ends after a fixed 40s, guarded by `_lustToken`. UNTESTED in game when written (2026-12-26).

## Outfit per specialization (V1.11)

- `char.outfitPerSpec` + `char.outfitBySpec[specID]` = customSetID, `false` (equipped gear) or nil (nothing chosen: switching leaves the outfit alone -- NOT the same as `false`, and the list highlights no row for it). `ApplySpecOutfit` runs on spec change.
- The Outfits page has a spec-icon row (`Addon:PlayerSpecs()`, `Addon.outfitEditSpec`, session-only) to set up any spec without switching. Choosing for another spec ONLY saves; it never touches `outfitPreview` or the avatar.
- **The settings preview shows that spec's outfit through a PER-MODEL override**: `model._avatarOutfitOverride` (customSetID / false / nil), resolved by `Addon:ModelOutfit(model)`, which `GetAppearanceSourceList(model)` and `CaptureBaseline` both use. The baseline check matters: the two models share one `_baselineTransmogInfo`, and capturing from a model wearing an override outfit would store the outfit as the player's real gear (the old "Show Equipped Gear does nothing" bug). Anything new that asks "is an outfit showing" about a specific model must ask `ModelOutfit(model)`, not `IsOutfitPreviewActive()`.

## Dressing Room and looks (V1.14)

- **A look is not a game outfit.** Looks hold any appearance, collected or not, so they live in `AvatarDB.global.looks` (account-wide), keyed `"look:<n>"`, as `{ name, slots = { [slotID] = { appearanceID, secondaryAppearanceID, illusionID } or false } }`. `false` is an EMPTY slot and `ApplyAppearance` undresses it. They are chosen through the same `customSetID` fields as outfits (`outfitPreview`, `outfitBySpec`); a STRING id means a look, a number a game outfit. `ModelOutfit` treats a deleted look as real gear, or `CaptureBaseline` would wait on it forever.
- **The page's in-progress look is `Addon.lookDraft`**, worn by the settings preview through `_avatarOutfitOverride = Addon.DRAFT_LOOK` while the page is open, so every existing refresh re-dresses it. While the draft shows, `ApplyAppearance` ignores the Display hide toggles. `RefreshOutfitsList` must not touch the preview's override while `Addon.dressingRoomActive`.
- **`SetItemTransmogInfo` returns `Enum.ItemTryOnReason`**, kept per slot in `model._avatarTryOn`. `DataPending` means nothing was drawn yet; `ApplyAppearance` retries the whole apply every 0.5s, at most 10 times.
- **WoW Forever draws only what your character could display**: a source with `canDisplayOnPlayer == false` comes back `Success` and is silently not drawn (measured 2026-11-18, set pieces on a Tauren druid). The page greys those out and explains; nothing can override it.
- ⚠ **Never flip the Wardrobe filters (`SetUncollectedShown` etc.) around a `GetCategoryAppearances` call.** The first build did, to show everything regardless of the player's filters, and on Forever it broke twice: a filter change lands in the background, so the call straight after got a half-filtered list (head 1 then 0, against 245); and Forever's `GetUncollectedShown` disagreed with the state actually in use, so the "restore" switched uncollected items OFF for good. Forever's Wardrobe has no "Not Collected" box to undo it, so `EnsureUncollectedShownOnForever` puts it back when the page opens (Forever only). The lists now follow the player's own filters.
- **Grid cells are 3D models**, a copy of Blizzard's Wardrobe set-up (`ItemModelBaseMixin:Reload`, `WARDROBE_MODEL_SETUP` in `Blizzard_TransmogShared`, the same on both clients but load-on-demand on Forever, hence copied): `SetUnit("player")` plus a few plain setup items, `TryOn(source)` for armour or `SetItemAppearance(visualID)` for weapons, `Model_ApplyUICamera` with `GetAppearanceCameraID`. These throwaway models may re-run `SetUnit`; the once-only rule above is about the avatar and the preview. A model only loads while visible, so cells are dressed only when `IsVisible()`.
- `C_TransmogCollection.GetCategoryInfo` returned nil names on Forever, so the weapon types fall back to a fixed table (`WEAPON_FALLBACK`). Sets exist on Forever too (`C_TransmogSets.GetAllSets()`).

## 12.1 rules this addon has already hit

- **Auras are secret while restrictions are in effect** (combat, encounters, M+, PvP). `C_UnitAuras.GetPlayerAuraBySpellID` is `SecretWhenUnitAuraRestricted` + `RequiresNonSecretAura`, so it returns *nothing* then. `Addon:PlayerHasAura` returns `nil` ("unknown") via `C_Secrets.ShouldAurasBeSecret`/`ShouldSpellAuraBeSecret`; callers must treat nil as "leave it alone", not "no aura".
- **Never register the settings window as a Settings canvas.** `SettingsPanelMixin:ClearCurrentCategoryCanvas` calls `SetParent(nil)` + `ClearAllPoints()` + `Hide()` on a canvas frame when you leave its category. The registered canvas is a separate launcher page at the bottom of `settings.lua`.
- **StaticPopup:** the edit box is `dialog:GetEditBox()` (not `dialog.editBox`); `sound` must be a `SOUNDKIT` id; pass per-show state as `StaticPopup_Show`'s 4th argument (`data`), which arrives as `OnAccept`'s 2nd parameter.
- **Colour picker:** `ColorPickerFrame:SetupColorPickerAndShow(info)`; `cancelFunc` receives `previousValues`. `SetupRGB` does not exist.
- **Dropdowns:** `WowStyle1DropdownTemplate` + `SetupMenu`/`CreateRadio`/`CreateButton`, never `UIDropDownMenu` (legacy, and a taint source). Tooltips go on with `HookScript`, since the template owns `OnEnter`/`OnLeave`.
- **Deprecated templates** live in `Blizzard_FrameXML/DeprecatedTemplates.xml`; check there before using an old template name. Sliders use `UISliderTemplateWithLabels`.
- **Pushing values into widgets fires their change handlers.** `RefreshAllSettingsFromDB` sets `syncingFromDB` so sliders don't write rounded values back.
- **AceDB** errors on deleting the active profile or copying a profile onto itself; `DeleteProfileByName` switches profile first.

## Development

No build, lint or test tooling ships with the addon. Edit in place, `/reload` in game -- enough for everything on retail, TOC/XML changes and new files included (never tell the user to relog). The VS Code Lua language server can do a syntax/error pass from the command line:

```sh
"$USERPROFILE/.vscode/extensions/sumneko.lua-3.19.1-win32-x64/server/bin/lua-language-server.exe" --check="<addon folder>" --checklevel=Error
```

- **Never write code with backslashes, `%` or `$` through `sed`/`perl`**: they mangle escapes (a font path becomes an invalid escape that only fails at runtime). Use the Edit/Write tools.
- **XML comments cannot contain a double dash**; it breaks the whole file with an unrelated-looking error. Reword prose so none appear inside `<!-- -->`.

## Releasing

Tagging is what publishes; pushes to `main` never reach CurseForge. `.github/workflows/release.yml` (BigWigsMods/packager) builds the zip on a `v*` tag, uploads it to CurseForge (project **1533608**, read from `## X-Curse-Project-ID` in the TOC) and attaches it to a GitHub release. It needs a `CF_API_TOKEN` repository secret; `GITHUB_TOKEN` is automatic.

- **`changelog.txt` holds only the version being built.** The packager uploads it verbatim as that release's notes. When a version has shipped, move its section to the top of `CHANGELOG-ARCHIVE.txt` (ignored by `.pkgmeta`, never ships) before starting the next one.
- **The top changelog section stays open (no date) until the user says to ship.** Work accumulates there; closing it is part of tagging.
- **Changelog entries are for players**: name the visible symptom. Metadata, CI, library bumps and docs get a commit message, not a changelog line.
- **`## Version:` is a literal in the TOC** (not `@project-version@`), because development happens in the live AddOns folder where a placeholder would show in game. Bump it by hand.

To ship:

1. Bump `## Version:` in `Avatar.toc` if needed; make sure `changelog.txt` covers exactly this version.
2. Add a `RELEASE_NOTES["<version>"]` entry in `welcome.lua`: a few player-facing highlights, NOT a copy of the changelog. A missing entry is not fatal (the update note still appears, without bullets), which is exactly why it is easy to forget. It is keyed by the TOC version string, so adding it early is harmless.
3. Dry run first: Actions > "Package and release" > Run workflow with `dry_run` ticked. Nothing uploads; the zip comes back as an artifact.
4. `git tag -a v1.7 -m "Avatar Continued 1.7"` and `git push origin v1.7` (substitute the version being shipped).

Three failure modes a green checkmark will not show (all hit on the sibling addons first; Squizzumables' CLAUDE.md has the original writeups):

- **Tags must be annotated (`-a`).** `git describe` ignores lightweight tags, so the packager ships an *alpha* named after the commit hash.
- **`actions/upload-artifact` skips hidden paths** and the packager builds into `.release/`; the workflow sets `include-hidden-files: true`.
- **`release.sh` skips a missing token silently and exits 0.** Look for `CurseForge ID: 1533608 [token set]` in the log; no suffix means the token is empty. The dry run also prints both secrets' lengths. But a green run with nothing on CurseForge's *public* API is not proof of a missing token: new files sit in approval and are invisible there. Check the author dashboard first.

Last shipped: **v1.14 (2026-11-18)**, the Dressing Room. The next change starts by moving its section into `CHANGELOG-ARCHIVE.txt` and opening V1.15.

**Bundled AceDB-3.0 must stay at least as new as other addons'** (MINOR 40 since v1.13, copied from Plater). The newest loaded copy takes over every database's methods, and MINOR 40 builds the character key differently on WoW Forever ("Name Surname" instead of "Name - Realm"): with an older copy here, the database loaded under one key and profile switches saved under the other, so the chosen profile reverted on every /reload. `Addon:MigrateForeverCharKey` (`core.lua`) carried existing Forever data across.

Tags list newest-first because the repo sets `git config tag.sort -creatordate` (local config; re-run it in a fresh clone). Versions like `1.10` sort before `1.9` alphabetically.

## Slash commands

| Command | Description |
|---------|-------------|
| `/avatar`, `/av` | Open the settings window |
| `/avatar toggle [weapon\|armor\|tabard]` | Toggle the avatar, or one part of the gear |
| `/avatar profile <name>` | Switch profile (case-sensitive) |
| `/avatar equip <link\|itemID\|itemID:bonusID>` | Try an item on the avatar |
| `/avatar unlock`, `/avatar lock` | Unlock to move/resize/rotate with the mouse |
| `/avatar notes` (or `changelog`) | Re-open the current release notes |
| `/avatar anim <id>` | Play any AnimationData id on the avatar, to find new ones |
| `/avatar help` | Usage |
