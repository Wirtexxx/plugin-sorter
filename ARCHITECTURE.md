# Architecture

How Plugin Sorter is put together, and where to look when you want to change something.

## The three parts

| Part | What it is | Where |
|---|---|---|
| **The app** | A SwiftUI window: the plugin list and card gallery, details, tasks, settings. | `app/Sources` |
| **The helper** | A small separate program inside the app bundle. Anything that has to *load* a plugin (check it, read its categories, take a screenshot of its interface) runs here, so a plugin that crashes or hangs takes down the helper and nothing else. It has no access to the app's Keychain. | `app/Sources/Helper`, entry point `app/Helper/HelperMain.swift` |
| **The script** | `sort-plugins.sh`, the only code that moves, disables or deletes anything in `/Library/Audio/Plug-Ins`. The app runs it through `Shell`. | `app/scripts/sort-plugins.sh` |

The landing page is a separate project in `web/`. `app/tools` holds the icon and screenshot generators.

## How the app is built

`app/build.sh` compiles the app and the helper with `swiftc` for Apple Silicon and Intel (macOS 11 and later), joins them with `lipo`, draws the icon, writes both `Info.plist` files and can package the DMG. The app is not an Xcode project.

`app/Package.swift` exists only so `swift test` can run: its `PluginSorterCore` target is everything in `Sources` except the `@main` file.

Two things follow:

- `build.sh` compiles every `.swift` file under `Sources` in one call, so **file names must be unique across all folders**.
- The helper is built from an explicit list, `HELPER_SOURCES` in `build.sh`. If you move or add a file the helper needs, update that list. A missed file fails the build.

## Layers

`app/Sources` follows the usual MVVM split, with subfolders by area inside the larger layers.

| Layer | What belongs there |
|---|---|
| `App/` | The app's entry point and its root view. |
| `Views/<area>/` | SwiftUI views. They read published state from a view model and call its methods; they hold no business logic. |
| `ViewModels/` | `ObservableObject` classes the views observe (`AppModel`, `ManagerLibrary`, `FLLibrary`, `Sorter`…). They turn what the services return into state. |
| `Models/` | Plain data: structs, enums, and the small stores that save it as JSON between launches (`CheckCache`, `PluginTags`, `KnownPlugins`). |
| `Services/<area>/` | Code whose job is to reach the disk, other processes, FL Studio or the network. |
| `Helper/` | Code that runs inside the helper process. |
| `Resources/` | The look (`Theme`, `Design`) and the translations (`L10n`: English, Russian, Ukrainian, German). |
| `Utilities/` | Small, general pieces: `JSONStore`, `Scheduling`, scrolling. |

**Where does a new file go?** A `View` goes to `Views/<area>/`. An `ObservableObject` that views observe goes to `ViewModels/`. Plain data goes to `Models/`. Code that touches the disk, a process, FL Studio or the network goes to `Services/<area>/`. A file that mixes layers goes where its main type belongs: that is why the JSON stores sit with their data in `Models/`, and why `UserPlugins`, which moves files in the user's own folder, lives next to `ManagerLibrary`.

A file should stay under about 400 lines. When a type grows past that, split it into extensions along its natural seams (`AppModel+Rows.swift`). `L10n.swift`, a table of translations, is the exception.

## Areas

Each row lists the files for one part of the product, with paths relative to `app/Sources`. Tests are in `app/Tests/PluginSorterCoreTests`.

| Area | Views | View models | Models | Services | Tests |
|---|---|---|---|---|---|
| **Window and list** | `Views/Main/MainView.swift`, `MainView+Banner.swift`, `MainView+Header.swift`, `MainView+List.swift`, `ProgressLine.swift`, `TasksView.swift` | `ViewModels/AppModel.swift`, `AppModel+Rows.swift`, `AppModel+Actions.swift`, `LiveProgress.swift` | `Models/CatalogState.swift`, `PluginCatalog.swift`, `CatalogExport.swift`, `KnownPlugins.swift`, `SupportDraft.swift` | `Services/Plugins/PluginInventory.swift`, `FolderStamp.swift` | `CatalogTests`, `ExportTests`, `InventoryTests`, `FolderStampTests`, `KnownPluginsTests`, `SupportDraftTests`, `ChannelVariantTests`, `ProductTests` |
| **One plugin** (row, details, labels, licences) | `Views/Plugin/PluginRowView.swift`, `PluginControls.swift`, `PluginDetailsView.swift`, `PluginDetailsView+FL.swift`, `PluginDetailsParts.swift`, `DetailsTab.swift` | `ViewModels/UserLabels.swift` | `Models/PluginFormat.swift`, `PluginTags.swift`, `LicenseVault.swift`, `DiskUsage.swift` | | `DetailsTabTests`, `UserLabelsTests`, `LicenseVaultTests`, `DiskUsageTests`, `StarTapTests` |
| **Checks and fixes** | | `ViewModels/ManagerLibrary.swift`, `ManagerLibrary+Checks.swift`, `ManagerLibrary+Script.swift` | `Models/ManagerStatus.swift`, `CheckCache.swift` | `Services/Plugins/PluginChecker.swift`, `PluginFixes.swift`; helper side: `Helper/Helper.swift`, `HelperModes.swift`, `ProbeHelper.swift`, `TagsHelper.swift` | `CheckCacheTests`, `FixTests`, `HelperTests` |
| **Sorting** | | `ViewModels/Sorter.swift` | | `Services/Plugins/Shell.swift`, `app/scripts/sort-plugins.sh` | `ScriptTests`, `ShellTests`, `SorterRunTests` |
| **Pictures** | `Views/Pictures/PluginCardView.swift`, `FLCard.swift` | | `Models/CardLayout.swift`, `CardShape.swift` | `Services/Pictures/CardPictures.swift`, `LocalPictures.swift`, `PictureDatabase.swift`, `PictureExport.swift`, `PictureShapes.swift`, `PluginCapture.swift`, `Thumbnail.swift`; helper side: `Helper/CaptureHelper.swift` | `CardLayoutTests`, `CardPicturesTests`, `CardShapeTests`, `LocalPicturesTests`, `PictureCardsTests`, `PictureDatabaseTests`, `PictureExportTests`, `PictureFetchTests`, `PictureShapesTests` |
| **Cleanup and uninstall** | `Views/Cleanup/CleanupSheet.swift`, `UninstallSheet.swift` | | | `Services/Cleanup/Cleanup.swift`, `Uninstall.swift` | `CleanupTests`, `UninstallTests` |
| **FL Studio** | | `ViewModels/FLLibrary.swift`, `FavoritesLibrary.swift`, `AppModel+FL.swift` | | `Services/FLStudio/FLDatabase.swift`, `FLFavorites.swift`, `FLCategories.swift`, `FLStudio.swift` | `FLDatabaseTests`, `FavoritesTests`, `CategoryTests` |
| **Settings and look** | `Views/Settings/SettingsView.swift` | | | | `ScrollGlideTests` |

Shared by every area: `App/ContentView.swift`, `App/PluginSorterApp.swift` (the window and the entry point); `Resources/Theme.swift`, `Design.swift`, `L10n.swift` (the look and the translations); `Utilities/JSONStore.swift`, `Scheduling.swift`, `ScrollGlide.swift`, `SmoothScroll.swift`. Their tests are `JSONStoreTests` and `LayoutTests`.

## How a scan flows

1. When the window becomes active, `AppModel` asks `FolderStamp` whether any plugin folder changed (a folder's modification date changes when a plugin is added or removed). If nothing changed, nothing is rescanned.
2. `ManagerLibrary.scan` calls `PluginInventory`, which lists the bundles in the plugin folders (`VST`, `VST3`, `Components`, CLAP, and the `Disabled` folder).
3. The list shows at once, each plugin with its last known state from `CheckCache`.
4. `ManagerLibrary.checkInBackground` works through the plugins one at a time. `PluginChecker` starts the helper through `Helper`, which loads the plugin with a time limit. The result goes back to the cache and the list.
5. `AppModel.allRows` joins each plugin's files with what FL Studio knows about it (`PluginCatalog` rows), and the views draw them.

Acting on a plugin (sorting, disabling, uninstalling) goes the other way: a view calls the view model. For the system plugin folder the view model asks `Shell` to run the script; for plugins in the user's own folder it moves or trashes them itself. `Uninstall` only finds an installer's leftovers and receipts: the removal still runs through the script. The list is scanned again afterwards.

## Where state is kept

| What | Where |
|---|---|
| Check results, categories, labels, plugins already seen, FL categories and picture records, the pictures taken by the app | `~/Library/Application Support/Plugin Sorter/` (`checks.json`, `plugin-tags.json`, `labels.json`, `known-plugins.json`, `fl-categories.json`, `fl-pictures.json`, `keep.txt`, `Pictures/`, `Removed favorites/`) |
| Small copies of pictures for the cards | `~/Library/Caches/Plugin Sorter/Thumbnails 2/` |
| Preferences: language, colour skin, list or card view, author tools | `UserDefaults` (`language`, `skin`, `viewMode`, `authorTools`) |
| Licence details the user chooses to keep | The macOS Keychain (`LicenseVault`) |
| FL Studio's own plugin database | `~/Documents/Image-Line/FL Studio/Presets/Plugin database` |
| The shared picture database | Downloaded from a public GitHub repository; see `PictureDatabase.swift` |

JSON files are read and written through `JSONStore`. A file that cannot be read is kept next to the new one instead of being overwritten.

## Rules that keep it safe

- **Only the script touches `/Library/Audio/Plug-Ins`.** Plugins in the user's own `~/Library/Audio/Plug-Ins` are moved or trashed by the app itself (`UserPlugins` in `ManagerLibrary+Script.swift`, and `ManagerLibrary.trash`). No other code moves or deletes plugin files.
- **Plugins load only in the helper.** Everything that starts it goes through `Helper.swift`, and every helper ends itself after a time limit.
- **Tests never touch the real system.** They build a temporary tree and run the script against it through `PLUGIN_SORT_ROOT`, and they give FL code a temporary folder. Tests must not depend on the machine's screen scale, macOS version or user folders.

## Building and testing

```bash
cd app
./build.sh           # builds build/Plugin Sorter.app (add --dmg for the installer)
swift test           # the unit tests

cd ../web
npm ci && npm test   # the landing page
```

See [CONTRIBUTING.md](CONTRIBUTING.md) for the rest.
