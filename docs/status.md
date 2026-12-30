# Status: EMSuiteUI 0.28.0 <!-- x-release-please-version -->

What is live. Both apps take EMSuiteUI by version range and build on it. Since 0.18.1 the manifest names the kits
at `github.com/EMSuite/...` (the old org address only redirected).

- The window shell (`ShellLayout`): rooms, toolbar, sidebar and inspector frames, the centre column, the centre's one or two
  panels (`WorkspaceCentre`: a remembered divider that a double click resets; `CentrePanel`: title, controls, readout; in a tight
  header a long title shortens to 160 pt, then the tool line and then the readout go as wholes, and a short tool line may stand again in the room a readout left; a short title stays whole), `LayoutPolicy`, `MenuActionRelay`, `ActivityLog` (each recorded event is also said to VoiceOver), `UITestingPlacement`; `InspectorSection` can start closed and draws a status glyph.
  The centre column's bottom area (`WorkspaceColumn`) shows its panes side by side with a toggle each (`ProcessAreaStyle.panes`, the
  default, 4DSTEM Studio) or as tabs, one at full width under a segmented header with one toggle for the area (`.tabs`, Electron
  Microscopy Studio; the selection is `PanelNavigation.selectedProcessPane`, `selectProcessPane` opens a shut area).
  The picture keeps its place: a `SteadyRow` holds words that come and go above the panes in a constant height, `offerProcessPane` (`.tabs`) brings a
  tab forward without opening a shut area (its toggle gets a dot, which `withdrawProcessPane` takes back), and a fitted picture hangs from the top of its pane
  (`LayoutPolicy.pictureAlignment`, `pictureFrame`). An app has to use them; neither does yet.
- The controls (`ShellControls`, `ShellInspector`): zoom and pan (the wheel zooms or pans by Settings, `ScrollWheelMode`; View > Pan Left, Right, Up, Down with ⌃⌘ and an arrow), `NumericField` (typing the shown text over a finer stored
  value sets it), `PaneFooter`, `ScaleBar`, colorbar, `HistogramChart` (each edge of the contrast window
  a handle with its number under it, a dragged one a hundredth of the window from the other at the least, a typed one as typed; pale and gray
  outside the window; the data's min · mean · max under fixed captions; the Log y-axis switch in its footer; with a `HistogramDetail` it draws
  the part of the range around the window where one hot pixel stretches the range, All values draws the rest too, and an image of whole
  numbers has no gaps between its bars), `SegmentedControl` and `SegmentedPicker` (a segment can be
  disabled, with its reason), the inspector row kit (on/off rows are `InspectorSwitchRow`; a host sets `inspectorDensity` to `.roomy` for 44-pt rows, buttons and segmented controls on one grouped ground and a larger histogram readout, the default `.regular` is the Mac size; a row's `help` text is its hover help, and in `.roomy` a press on its label opens it).
- `zoomKeepsScale(_:box:)` (`ShellControls`, opt-in per pane): a zoomed picture keeps its size on screen, and its place
  under the pane's top centre, when its pane changes size, within the limits of zoom and pan.
- File names (`ShellControls`, unreleased): `FileNameText` breaks a name at its own signs ("_", "-", "/", before the extension), not in its
  extension. A part without a sign breaks inside only when it is longer than 32 characters.
- Words for units and code names (`ShellControls`, unreleased; the shared rooms do not use them yet): `UnitWords` gives a stored unit its label, its name and what
  VoiceOver says ("detector_px" is "detector px", "nm^-1" is "nm⁻¹"); `UnitReading` writes a number with its unit, a length in the unit that suits its size ("2.57 nm" for 0.00257 µm); `CodeNames` turns a stored key into a row title; `CodeNameCheck` finds code
  names, workshop terms, program numbers and foreign decimal marks in a text, for tests and UI journeys. Stored names and files do not change.
- Picture tools (`ShellControls`, opt-in per pane; 4DSTEM Studio uses none): `pictureTools(_:selection:)` puts the app's tools beside the
  picture as a strip of icons with words, targets of at least 44 pt, one in hand; `pictureZoomControl(_:)` puts Zoom Out, Fit and Zoom In
  in its trailing bottom corner, on a dark plate of 28 pt whose targets reach past it to 44 (`PictureControlMetrics.zoomCorner` is what they take of
  the pane), and `PaneFooter` keeps the scale bar and the colour key clear of them; `PictureToolLine` names the tool in
  hand and its instruction in the pane's header (`CentrePanel(toolLine:)`). The EDS room's region tools stand beside its maps when the app
  sets `EDXRoomState.toolsBesideMaps` (off by default on the Mac, on by default on iPad); `regionTools(_:room:answersShortcuts:zoom:)` does the same for an app's own map room.
  Under the region tools stand Zoom In, Fit and Zoom Out for all maps at once; an app's own room gets them by handing in `zoom`.
  An app whose own menu lists the EDS room's files sets `EDXRoomState.showsExportSection` to false (default true), and the inspector
  has no Export section.
- The iPad frame (`ShellPad`, unreleased, iPad only on screen): one window for both iPad apps. `PadFrame` takes values and views and puts the
  picture edge to edge under the system toolbar (library, name, steps or a steps menu, Undo, Redo, Export, Settings), the tool strip, the
  bottom line with its sentence, verb and tray, the settings (a panel, or the tray's second tab) and the zoom buttons; one
  picture, or a main one with an equal, a small one in its corner, a strip under it or a spectrum (`PadPane`,
  `PadPictureView`, `padPictureCorner`). The picture moves only when the tray or the settings open or close, the window or the text size changes, another
  step or file is opened or the app changes the step's parts (`PadStage`), never because words or a table change. Under 700 pt the zoom buttons
  stand at the end of the tool row where both fit; in the lowest windows an open tray or a grown line can leave them no room, and they go, with Swap. At Fit they stand on no picture where the window has the room, and stay there when a switch shows another figure or Swap is pressed, unless a scale bar, a small second picture or a spectrum comes to lie there; where
  they do stand on one, they give way to a handle under them (`padHandles`), and `PadPictureContext.covered` tells the canvas where they are (`PictureCanvas(covered:)`). A map over a spectrum has them on the ground beside it, on the map, or, where that is too small for them, at the spectrum's top. A step without settings says so (`PadStage.hasSettings`), and before a file is open there are none. At the accessibility text sizes the line has the headline, a doubt if one is named, and the tray the rest; a verb or
  tool that is off says why when it is pressed. The settings' rows use `InspectorLegibility.high` (values in the primary colour, no label and no read-only value cut at
  larger text), which an app on the Mac gets only by asking (`\.inspectorLegibility`). `PadFrameLayout` holds every place as arithmetic on the window's size; `PadFrameState` holds what is open; `PadIdentifiers` names the controls for UI tests.
- One undo for every change (`ShellUndo`): `UndoRecorder` puts what a person changes by hand (marks, the FFT box, a detector, a
  calibration ring) on the window's own `UndoManager`, for the Edit menu, ⌘Z and iPad's three fingers. A drag is one step, and so is a
  held arrow key; a cancelled drag is none. A step runs only where the state is as it left it, on the same file, and
  tells the app when it can't. `UndoName` words the steps ("Move FFT Box", "Remove All Spots"); `UndoButtons` with `UndoAvailability` are the toolbar's pair.
  Each step is an undo of its own, whenever the run loop turns; an app makes one of several with the manager's own `beginUndoGrouping()`
  and `endUndoGrouping()` (whatever follows such a group, or anything else the app registers itself, in the same event joins it in one undo, a step too). Known on iPad (Simulator, 28 Dec 2026): ⌘Z as the very first key after the app starts does nothing, in a bare
  SwiftUI app too; any other shortcut before it cures it, and the button always works.
- The picture look (`PictureLook` in `ShellControls`, unreleased): what stands on a picture has one dark plate and one family of type, readable on a
  white map and on a dark pattern, in light and in dark windows (`picturePlate()`, `pictureLabelPlate()`, `PictureZoomBadge`, `PictureKey`; the
  scale bar and the colour bar use it), and a mark drawn on a picture has a dark edge, its own width at any zoom and one colour in both
  appearances (`strokeOnPicture`, `strokedOnPicture`, `labelsOnPicture`, `pictureMarks()`). A spot has one mark (`SpotMark`): a ring where it
  was found, a dashed one where nothing explains it, a dot where a phase puts it, as large as the spot should be bright, a diamond for a second
  phase; one that only double diffraction gives is hollow. `PictureStage` is the quiet ground behind the pictures, and
  `pictureEdge()` a hairline round one in a dark window. `ReadingNumber` writes a number on screen as a paper does ("8.75 × 10⁻⁴", a real
  minus sign); a file keeps its decimal point.
- The plot look (`PlotLook` in `ShellControls`, unreleased): every plot has the same lines, numbers and axes, in light and in dark. What was
  measured is a line on a soft fill, a fit or a simulation a plain line, a background a dashed one (`PlotInk`); the vertical axis has its numbers
  on the left and its name over them, there are quiet lines at those numbers only, and the curve fills the width. A Swift Charts chart takes it
  with `plotAxes(x:y:key:)`, its axes worked out by `PlotAxis` (`spanning`, `fitting`, `log`). The line profile, the histogram and the EDS
  spectrum have it; exported figures keep their own.
- The Metal image view (`ShellMetal`): `MetalEngine`, `MetalImageView` (raw pixels at their own bit depth, a linear or log
  display transfer drawn in the shader; `sampling: .linear` draws a coarse simulated scan smooth, its values blended
  bilinearly in the shader, while recorded data stay `.nearest`, the default; RGBA and figure exports stay nearest),
  `MetalDisplayTransform`, the shared colormaps (gray, viridis, magma, inferno, cividis, RdBu, and the cyclic twilight for phases and
  angles), each with its gray for points without data (`ColormapKind.noDataRGB`, a light one on Cividis), and their shader (compiled from
  source when the bundle has no metallib); `ImageViewport`, one zoomable container for every
  room picture.
- On iPad (`ShellMetal`, `ShellControls`, `ShellInspector`, `ShellLayout`, `ShellHelp`; seen in the Simulator, not on a real iPad): two fingers
  zoom and move a picture together and one drags it (`TouchZoomPan`), a trackpad and a mouse work as on the Mac, controls and inspector
  rows are 44 pt high by default, the divider between two panels has a handle. The Mac's code stands beside it unchanged.
- The canvas (`ShellCanvas`, `docs/canvas.md`): marks on a picture by finger, Pencil or pointer: spots, lines, frames, outlines and
  angles, with handles, a loupe beside the finger, a value and buttons beside the mark, clear of what the app lays over the picture (`covered`). A room can ask
  for square boxes, for boxes that move by their inside, and for a line's width as a strip. The Pencil is simulated, never used for real.
- The spectroscopy room (`ShellSpectroscopy`): map tiles (with an overlay slot) and the fitted map grid, the colour mix (at the start the
  three strongest elements), regions (draw, edit, list, a keyboard route; Esc returns to the arrow tool), spectrum and profile panes, the
  periodic table, the map display popover, which a map's name opens (on iPad its scale bar). The name stands behind a dot in the map's
  colour, full while the map is in the mix; the mix names its maps; the maps share one scale bar. A net map is drawn over 0 to its
  brightest structure (`EDXMapFilter.netRange`), so one hot pixel leaves no weak element black.
- By touch (iPad, and a Mac whose host sets `inspectorDensity` to `.roomy`): a tap on a map marks the pixel on every map with each map's
  value and lays its spectrum over the region's (in the selected region too; the region stays, a button leaves it), a tap on the spectrum reads the peak under it and names its line with those too near to tell apart
  (`EDXPeakNames`), and what the Mac does by click, key or right click has a button
  (a map in or out of the mix, delete a region, close a polygon, an element's role and lines). `PeriodicTable` is chips and a sheet with
  44-pt cells there. An app's own map tiles take part by passing `MapTileProbe`. The EDS room is one large
  picture there with a chip per element over it (`EDXElementChips`), the three strongest in colour at the start, and the spectrum shows
  in the same colours what each map is summed over; the maps side by side are a press away. The spectrum and the results share one
  place where the window is too narrow for both. The tool strip and the zoom buttons stop growing at `xxxLarge` and show large under a
  long press; the sentence over the maps takes the lines it needs. Seen in test pictures from the Simulator, not yet in an app.
- The EDS room in parts (`EDXRoomParts`), for a window with its own frame: `EDXMixPicture`, `EDXMixElements`, `EDXSpectrumPicture`, `EDXResults`,
  `EDXRoomSettings`, `EDXRoomState.sentence(for:)`, and `reading(in:)`, `clearReading()` and `zoomSpectrum(_:in:)` in place of the spectrum's header, with `edxRoomLife` once on the view that stays. The results list the regions only where
  they add something: the only region's pixels and counts stand under its own results, several are compared by at%,
  each from its own fit once Quantify has run. The regions CSV has these numbers as `fit_net_`, `fit_wt_` and `fit_at_` beside the line windows'
  (which have no composition with computed k-factors), and `get_eds` as `region_rows`. The table never scrolls sideways: in a narrow place it
  lists the numbers downwards with a column for each region, then the regions one under the other.
- The shared EDS room (`ShellEDXModel` and `EDXRoom` in `ShellSpectroscopy`, 0.4.0): the model and session (`EDXSession`, regions,
  pins, maps, exports) that both apps showed as copies; each app passes `EDXRoomHost`, `EDXRoomActions` and its Open panel
  extensions. Results name the kept region, carry the whole value and its sigma, and say no "unvalidated"; the typed-k and
  factors sheets read either decimal separator and keep their accessibility identifiers. The wt%, at% and thickness maps are drawn
  from the net counts pooled by the display filter, so few counts do not turn a map around, and too few stay dark; the readout and the exported
  tables keep each pixel's own value (#357). The specimen's density can be typed for the absorption correction (#380); without one it is
  the weight mean of the elements, which is wrong for oxides and nitrides, and the line under the results says that none is typed. Another file
  starts without the last one's thickness and density. The absorption switch is off and disabled exactly where the kit refuses the file's
  geometry, so a GMS file that states its tilt and detector has it. An app can mark a spectrum
  intensities-only (`setIntensitiesOnly`, an SEM spectrum as exSpy treats it): the fit shows net counts and no at%, for elements with L and M lines too.
  A picked element without a row in the results says why (`EDXNotQuantified`): under the table, in the results CSV and at the agent door.
  `EDXSession.work` is what a person did on a file (elements, regions, lines, settings; no results; a background kept with a file stays with it, the next file starts on the one last picked) as a Codable value, and
  `open(url:restoring:)` or `restore(_:on:)` starts the room on it; `onBind` tells the app of each image the room begins on, whichever
  button opened it, `onWillReplace` is called before it goes, `startOver()` clears it, `workLeftOut` says what a
  restore could not use, and work of a newer version comes back unchanged (#325). `complete(from:on:)` adds work read after the
  person's first click to what they did; `settled()` returns once Auto ID has answered on the image.
- The crystal view (`ShellCrystal`, `docs/crystal-view.md`): a phase's unit cell in 3D with RealityKit, seen down the beam in
  parallel projection, turned by drag, ⌥ drag, two fingers, the arrow keys and VoiceOver actions (on iPad also a tap for an
  atom's name and a menu in the corner); plain atoms, a cell and an orientation
  in, orientation changes out; its own element colours in one file; a still mode and an offscreen snapshot. Space filling,
  coordination polyhedra, shared sites and perspective are drawn when `CrystalView` is given a `CrystalAppearance`.
- Figures (`ShellExport`, since 0.14.0): a figure as one value, `FigureScene` (a picture at its own pixels, paths,
  markers in six shapes, one-line labels, a ruled table, a legend; 90, 140 or 190 mm wide, 7 pt Helvetica), drawn by
  `FigureRenderer` as PDF and SVG with live text and as PNG, each carrying its title, software line and methods record. Two shared
  layouts (`FigurePlot`): a spectrum as one path in a framed plot with round ticks, titles and labelled lines, and a map as its
  picture with a vector scale bar and a key (colour boxes or a ramp), and maps side by side as panels (`FigurePlot.panels`),
  which the EDS room writes as Maps PDF… and Maps SVG… beside Spectrum PDF… and Spectrum SVG…. Every map in the EDS maps figure
  carries its colour scale with the values at the picture's two ends, and how the maps were made stands once under them all. Core
  Graphics and Core Text only, off the main actor. The methods record (`MethodsRecord`, schema `emsuite.methods/1`,
  `docs/schema/emsuite.methods-1.schema.json`): app, kit and reference versions, sources by file name, size and SHA-256 with
  their calibrations as FormatoCore's `FormatoMetadataEntry` and `FormatoProvenance`, phases with source and licence, steps
  with every setting, results, what was drawn, what to cite; canonical JSON (sorted keys, shortest round-trip numbers) that
  refuses a path, and `MethodsParagraph`, the paragraph for a paper. Pins M1 and M2: golden records and paragraphs.
- Orientation figures (`ShellOrientation`), for both apps on Mac and iPad: the colour key of an orientation map in the eleven Laue
  groups (`OrientationKeyView`; `SmallOrientationKey` for a strip beside a map), pole figures and inverse pole figures as densities with contours or as single orientations
  (`OrientationFigures`), the misorientation chart (`MisorientationChart`), and all of them as `FigureScene`s to export
  (`OrientationScene`). The mathematics is DiffractoKit's (orix 0.15.0); this target draws it. A tap reads a place, a drag moves
  the probe. A pole figure lies as the caller's map lies (`SampleAxes`: sample X right, up, left or down), and a room can link the
  two: a circle of 1 to 45° round the probe, widened by its handle or the + and - keys, gives the map points with a pole inside
  it, and the poles of a map point are marked on the figures. Checked against orix 0.15.0 and pyxem 0.21.0
  (`tools/shell_orientation_reference.py`): colours to 1e-7, corner names and places, points. Maps with orix's point groups and
  maps in DiffractoKit's standard setting (`CrystalFrame`) are both drawn; a cell that lacks the map's symmetry in its frame, such
  as a monoclinic one with b unique under a point group with c unique, is refused. One intended difference: densities are smoothed
  on the sphere (von Mises-Fisher kernel, 5°), as MTEX does, not in orix's bins of azimuth and of the cosine of the tilt. orix's
  bins read a pole near the middle of a figure too low and in the wrong place: a cube texture of 5° spread 4.7 in the centre of
  {100} and 26 at the rim, which is the same pole (22 at both here), and a texture at [103] has its maximum at [001]. Along the
  curved border of m-3m and m-3 they read a sample without texture as 0.5 to 1.25. Checked against a sum over orix's poles, one by
  one, in Python (1 %), and against orix itself where its bins are square, 53° from the middle. DiffractoKit still gives orix's
  numbers; when it has the sum on the sphere (DiffractoKit#309), `DensityField` reads that. Pictures of the views from macOS and
  the iPad Simulator have been looked at; no hand has tried the probe or its circle on a screen yet.
- The agent door (`ShellAgentDoor`, since 0.6.0): a local API, off until the person turns it on in Settings, through which
  an agent on this Mac looks at the app's open windows; each app registers its own tools. The app is the MCP server itself,
  over HTTP at `/mcp`; Claude desktop connects through the extension in `DesktopExtension/` (`docs/agent-door.md`). Since
  0.7.0: typed inputs and tools that act (`AgentParameter`, `AgentTool(acts:)`), behind a second switch, "Let agents run
  analyses" (`runsAllowed`). The EDS room's tools are written once for both apps (`ShellEDXAgent`): `get_eds`, `set_eds` (elements,
  regions, lines, and the background, one of three, each with the estimator it was checked with, and other fit settings), `run_eds`, and `EDXDisplayAgentTools`
  for how the maps are drawn: `get_eds_display` (each map's colour, window, gamma, histogram and percentiles, the colour mix), `set_eds_display` (named colours, a colour-blind-safe set, colormap, window,
  percentile clip, gamma, Reset Range, the mix, the figure's switches), `read_eds_point` (each map's value at a pixel, the counts and
  the likely lines at an energy) and `get_eds_figure` (the maps as Maps as PNG… draws them,
  all or a chosen few side by side).
  An app that sets `AgentDoor.jobHost` also has `run_steps`, `get_job` and `cancel_job`: a list of its tools run as one job.
  Named accesses (unreleased): a key per agent that looks only or looks and runs, expires and is revoked by itself, with the MCP
  configuration written to a file; an app shows them with `AgentDoorSettingsSection(accessList: true)`. The one token stays good.
  On iPad the door is for tests: only a debug build has the listener, no pane turns it on, and a test that launches the app opens
  it (`openForTest`, `docs/agent-door.md`). No iPad app opens it yet.
- Snapshot tests (`ShellSnapshotTesting`, test support for this package and the apps): a view drawn in light and dark and
  compared with its committed PNG on CI's macos-26 leg; new and changed pictures are attached to the pull request. In the
  iPad Simulator a view has a picture of its own, `<name>.ipad.<light|dark>.png` (run by hand, no CI leg yet).
- The Help menu (`ShellHelp`, since 0.14.0; the crash and hang reports since 0.15.0): `HelpCommands` puts the support page, the documentation and Report a Problem… in place of the
  missing help book; `FeedbackWindow` shows the person's report with a diagnostics summary (version, channel, macOS or iPadOS, model,
  memory) and opens it as an email or a GitHub issue draft in their own apps; `DiagnosticReportCollector` keeps the system's
  crash and hang reports in the app's own folder, which the window shows. The app sends nothing.
- The states of a pane (`ShellStates`, unreleased): `LoadingScreen` (how far, how long still, Stop; the file's preview or a drawing that
  fills as the file arrives, the spectrum's excepted), `EmptyScreen`, `ProblemScreen` and `problemPanel` (an error in words with a way out, in the pane or over data
  that is still good, at its foot or its head) and `OversizeScreen` (a file larger than the memory, with the ways that fit).
  `InspectorPlaceholder` (`ShellInspector`) is the inspector's side of it. `WaitProgress` works out the time
  left, `Problem` words an error, `StateLine` gives a wait, an error or a file too large as one line for the iPad frame. No room of either app uses them yet.
- Quick Look (`ShellQuickLook`, unreleased): 4DSTEM Studio's thumbnail pixels and preview card moved here for both apps'
  extensions, the card now with a scale bar from the file's pixel size (the detector step for a pattern) times the frame's
  decimation, through ImagoKit's `ScaleBarMath`. 4DSTEM Studio still builds its own copy until it switches.
- The library (`ShellLibrary`, unreleased, `docs/library.md`): the view both apps open with on the Mac and the iPad, cards on a page or rows in a
  panel by its width (`LibraryView`, `.libraryPanel`): the recent files with pictures, Open, folders looked through in place, the app's examples.
  `LibraryModel` reaches a file again after a restart, after it was moved and after an update of an iPad app, downloads one that is in
  iCloud, opens files that belong together (`.mib` with `.hdr`) as one, and says in the file's own row what is the matter and what helps.
  The logic is tested against a stand-in for the system; access after a restart on an iPad is not proven on one yet.
- The phase library (`ShellPhaseLibrary`, since 0.15.0): a `Phase` (name, notes, source, the structure as DiffractoKit's
  snapshot and the fingerprint it came with, so an edit shows), kept one folder per phase in Application Support with the
  downloaded file beside it; `MaterialsProjectClient` searches and downloads politely (one search at a time, a pause while
  typing, a day's cache in memory, short timeouts, offline fails at once) with or without the person's own key, which
  `APIKeyStore` keeps in the login keychain.
  The Add Phase sheet (`ShellPhaseViews`, first slice): search as you type (element symbols or a formula, always on
  the open service), the exact match first (the elements alone, such as Si for "Si"), then fewer elements, then the most stable, each match's formula written as the preview names it (GaAs, not the
  service's AsGa) and named by its space group beside its id (F-43m (216), P6_3mc (186), or the crystal system where
  no group shows; read by DiffractoKit from the row's atoms, off the main actor), a preview of the chosen entry with a still picture of its unit cell
  (the crystal view's still mode, with the kit's bonds and a spoken description), a note that its cell is the Materials
  Project's computed one, its id and CC BY 4.0, Add, and
  Open CIF… (the sheet closes before the app's file dialog); each empty, offline or failed state says what to do next.
  The Materials Project settings pane (`MaterialsProjectSettingsPane`): an optional key pasted, tested with one request
  and removed, one sentence on what is sent, and the citation the Materials Project asks for.
  My Phases (the sheet's second page, `MyPhasesView`): each phase's name and notes, its source and credit, Reset to Source and
  Delete. `PhaseLatticeFields`, for a room's inspector: a field for each lattice parameter the phase's symmetry leaves free
  (DiffractoKit's `editingLattice`; the tied ones follow, a change of Laue class is refused), an edit marking the phase
  edited, and Reset to Source reading its source again. On iPad both pages of the sheet show the list and the chosen entry one at a
  time where the window is narrower than 600 points or the text is at an accessibility size.
- Memory (`ShellMemory`, unreleased, used by no app yet): how much a scan, a spectrum image or a calculation may take on this device.
  `MemoryBudget` answers in bytes, which the app claims in the ledger and hands to a kit as a plain limit: on a Mac the shares of its memory both apps used
  before, on an iPad the same shares of what the system gives the app, and never more than is free less an eighth in reserve. `plan(_:)` says for a 4D scan: kept, read
  from the file in tiles, or refused in words. `MemoryLedger` counts what is promised but not yet taken, so that two files opened
  together do not pass the limit; `MemoryRelief` gives caches back when the system warns. `ScanMemory` holds a scan, its tiles or a
  cache in memory that stops counting when it is let go, which a large Swift array does not (macOS 27). For tests a debug build takes
  `--memory-limit-gb 3` and `--address-limit-gb 8`: the Simulator, which has the Mac's memory, then warns and ends the app as an
  iPad would.

Since 0.3.2: 0.4.0 (2026-10-29) brought the shared EDS room; 0.5.0 (2026-11-01) `ImageViewport`, the keyboard and zoom routes,
the narrowed EDS room API and the deletion of the superseded map tile API; 0.5.1 (2026-11-05) the EDS sheet and header fixes.
Details and the migration notes: `CHANGELOG.md`.

Builds with Xcode 26.6 (macOS 26, what the apps' CI builds it with) and Xcode 27.1; CI runs `swift test -c release --parallel`
on both on every push (the Metal tests skip on a runner without a Metal device). What is open: the GitHub issues.
