# The library

The view both apps open with, and the panel over a picture that changes the file. `ShellLibrary` has the list, the way to each file and the views; the
app opens the file and says what it was.

## What an app does

```swift
let library = LibraryModel(
    recents: LibraryRecents(store: LibraryStore.standard()!),
    pictures: .standard(),
    extensions: ["dm3", "dm4", "mib"],          // what the app opens
    sets: LibraryFileSet.fourDSTEMStudio,         // which files belong together
    system: .live,
    ownFolder: URL.documentsDirectory,             // iPad only
    examples: [LibraryExample(name: "Gold", kind: "Diffraction pattern", picture: url) { try await app.openGold() }],
    host: LibraryHost(picture: { await LibraryPicture.firstFrame(of: $0) }) { access in
        try await app.open(access)                 // returns once it is on screen
        return LibraryOpened(kind: "4D-STEM scan", picture: app.libraryPicture)
    })
```

- One model for the whole app. `LibraryView(model:)` fills the window while nothing is open; `.libraryPanel(isPresented:model:library:)` shows it over a picture.
- Every way in goes through the model: a drop, Open With, `onOpenURL`: `library.open(urls)`. Give all files of one choice in one call, or a pair opens as
  two halves. They arrive in pieces: on the Mac `onOpenURL` gets only the first, and the app delegate's `application(_:open:)` the others. The app collects
  both first, as Electron Microscopy Studio's `OpenURLRelay` does.
- A file that is only read with another belongs in the view's `contentTypes`, so that both can be picked together, and not in `extensions`: with `txt` there
  every note in a folder is a row. One picked beside other files without its own lead (a `notes.txt` beside pictures) is left out.
- `LibraryAccess` is the permission to read. Keep it while the file is open and call `release()` at the close; `library.openFile = nil` goes with it.
- Throw what a person can read. `LibraryNeedsFolder("…")` makes the row offer Choose Folder; `CancellationError` leaves no message.
- `setPicture(_:for:)` when a result shows the file better than its first frame. Merlin and EMPAD have no first frame here: give a picture.
- `.libraryPanel` belongs around the picture, not around the page that fills an empty window. It leaves when a file has opened, and comes by itself when
  one can't be opened or has to be downloaded, and for a dropped folder. An app that shows the library otherwise watches `library.panelWish(for:)`.
- Put `.libraryWindow()` at the root of each window. The page and the panel that follows it are then one: when two files were picked on the page and one of
  them can't be opened, the panel over the other says so. A view in it says which window a drop came to: `@Environment(\.libraryWindow) var window`,
  `library.open(urls, from: window)`. Without it every window's panel follows.
- On an iPad the library can't see what lies beside a picked file that also opens alone: the map of an `.up1` or `.ebsp`, the `.emi` of a `.ser`, the header
  with the scan's shape beside an EMPAD `.raw`, a JEOL file's `.asw`, the `.txt` with the scale of a Hitachi or JEOL SEM picture; nor a file of another name: an EDAX map's `.ipr` (`Live Map 2_Img.ipr` beside
  `map.spd`: without it there is no pixel size) or NORDIF's `Background acquisition pattern.bmp` (without it the mean pattern takes its place). Where that matters, throw `LibraryNeedsFolder`; never guess the shape.
- An EMPAD `.xml` names its data itself: where the app can't read that file, throw `LibraryNeedsFolder` with both names.
- A Mac app with several windows (`opensSeveral`) is asked to open a file it shows already; it brings that window to the front.
- `PrivacyInfo.xcprivacy` needs `NSPrivacyAccessedAPICategoryDiskSpace` with the reasons `E174.1` (the room is checked before a download) and `85F4.1` (and
  shown when it is too little), and `NSPrivacyAccessedAPICategoryFileTimestamp` with `DDA9.1` (a folder shows its files' dates), `3B52.1` and `C617.1`
  (the date of a file that was picked, or that lies in the app's own folder, says whether it was written over).
- What the app keeps itself and that is no file, a simulation, goes in with `shelf: LibraryShelf(…)`: a button New Simulation, and rows among the recent
  files by their date, each with three dots for Rename, Duplicate and Remove. The app owns the store; `items` is read while the list is drawn, so give it from an
  `@Observable` one. `remove` deletes at once and returns what brings it back; the library offers Undo in the place of the row for 10 seconds, with VoiceOver
  for 40, and then lets it go. `begin` returns nil while there is nothing to keep yet; set `library.openFile` when there is. Remove All takes files and folders
  only. An opened file that the app turns into one of its own is said by `LibraryOpened(kind:kept:)`: it gets no row.
- The Mac's Open Recent list is taken over once with `recents.adopt(_:)`.
- An iPad app needs `UIFileSharingEnabled` and `LSSupportsOpeningDocumentsInPlace` in its Info.plist, or files opened from Files are copies.

The panel stands where the iPad frame puts the library: at the left, 348 pt wide or as wide as a narrow window, over the top row and below the window's
own buttons. It has its close button by itself. For UI tests it is `library.panel`.

## How it behaves

- A bookmark keeps the access after a restart; a file that was moved is followed. An iPad app's own files are kept by their path under its folder, because
  an update moves that folder.
- An iPad app may read the picked file and nothing beside it. For half a pair the row names the other file and asks
  for the folder, which is remembered; if the file is not in it, the row says so.
- A file that is not on the device is downloaded before the app sees it, after a look at the free space. Stop is in its row.
- One file opens at a time. What is still on its way when another is chosen is stopped. After Stop the row is what it was before.
- Files picked together stand in the list before the first one opens. The parts of one save are one row, whichever of them were picked.
- A Merlin save in several files is recognized as FormatoKit's `MerlinSet` reads it: `default1.mib`, `default2.mib` beside `default.hdr`, up to the
  first number that is not there. A `default.mib` there is a pair with that header and a row of its own. One exception: a numbered file with a header
  of its own is a scan of its own here, where `MerlinSet` counts it with the others.
- A file that was written over loses its old picture. An old file in the Trash is never read in place of the one beside it.
- A file that is gone keeps its row, with Find and Remove. The library never deletes a file; it removes its own small pictures with their rows.
- 100 files and 12 folders are remembered; of many files picked at once, the first opens and 50 wait in the list; a folder shows 2000 entries.

The cloud sign stands on files in a folder. The recent files don't have it: finding out would wake every disk and server at each launch.
