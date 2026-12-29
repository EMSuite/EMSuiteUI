# The crystal view (`ShellCrystal`)

The phase in 3D beside its pattern: atoms, bonds, the unit cell and an a, b, c triad, seen down the beam with a
parallel projection, so the atom columns line up the way the pattern is indexed; perspective is a choice
(`CrystalAppearance`). Shared by the Simulation window, the Diffraction room after Index and the Add Phase preview
(plan 5.1, design 5.4). EMSuiteUI issue #193.

## What goes in and out

- `CrystalScene`: atoms in Å (Cartesian, crystal frame), bonds as pairs of those atoms, the cell. The target imports no
  kit. The app maps its structure into `CrystalSite`s and DiffractoKit's bonds (row K8: site, site, image) into
  `CrystalBondInput`s, and `CrystalScene.unitCell(cell:sites:bonds:repeats:)` lays out one cell the way VESTA draws it:
  a site on a face, edge or corner appears on each one it touches (diamond Si 18 atoms and 16 bonds, fcc Al 14), and a bond
  is drawn where both of its ends are drawn. The view computes no number a user reads.
- `CrystalCoordination`: a scene with the polyhedra its bonds span, for the view that draws styles (`CrystalAppearance`).
- The orientation is a `simd_double3x3` in py4DSTEM's convention, the value DiffractoKit's `CrystalOrientation` holds:
  its columns are the view x, y and z axes written in the crystal frame, z from the sample towards the source, so the beam
  runs into the screen. A crystal vector v appears on screen at Mᵀv. The camera never moves; the crystal turns.
- Out comes `CrystalOrientationChange`: `isFinal == false` while a drag runs (view state, may drive the pattern each
  frame), `true` when the drag ends or for a key press or an action. Then the app writes it to its document, with undo.
  Snapping to a zone axis and naming the nearest one are the app's.

## Interaction

| Input | Turn |
|---|---|
| Drag | Tilts about the screen axes (right turns the near side right; 400 pt = 180°); a finger's counts from 10 pt on, so a tap or the landing of a second finger does not tilt |
| Two fingers turning (iPad, a trackpad) | Rotates in the plane with the fingers |
| ⌥ drag (Mac) | Rotates in the plane about the beam |
| ← → ↑ ↓ | Tilt by 1° |
| ⌥ ← ⌥ → | Rotate in the plane by 1° |
| VoiceOver | One element: the app's label (phase, zone axis, tilt), the view's value (atoms per element, bonds, cell; with an appearance what the style draws, a shared site as one with its occupancies, or that the drawing failed); actions Tilt Left, Right, Up, Down, Rotate Clockwise, Counterclockwise, Return to Zone Axis |
| Context menu (Mac) | Copy Image, Return to Zone Axis |
| Menu in the top left corner (iPad) | Return to Zone Axis, Copy Image, and every turn by 1°; it stays open over the turns |

Hovering an atom, or tapping it on iPad, shows a chip with its symbol and name (a finger reaches the nearest atom within 22 pt); the legend in the top right names every element drawn. Both are
picked by the view's own projection (`CrystalProjection`; with an appearance `CrystalViewpoint`), not RealityKit hit testing. On iPad
the chip keeps clear of the menu button (`CrystalChipPlace`). Under Differentiate Without Color the
visible atoms carry their element symbol. An orientation set from outside (a typed zone axis, Return to Zone Axis, Index)
turns over 0.35 s, or crossfades under Reduce Motion; drags and key steps are set at once.

`CrystalInteraction.still` draws the same picture with no gestures and no focus (the Add Phase thumbnail).
`CrystalSnapshot.image` renders a picture with no window (Copy Image, tests, the agent door; with an appearance
`CrystalPicture.image` does) and `CrystalSummary` holds the
view's state as Codable data (atoms and bonds per element, cell lengths, orientation, view direction) for the door's
`get_crystal_view` (app #846).

## Look

This is the view without an appearance; "Styles and the lens" below says what an appearance changes. The colours are the same.

Our own element colours (`CrystalPalette.swift`, one file, Paul 23 Nov 2026): familiar hues, each at 3:1 or better
against the stage, which stays dark in light and dark appearance. Ball radius 0.35 Å + 0.25 × the covalent radius (Cordero
2008); bonds as two halves in the colours of their atoms; the cell in thin unlit lines (heavier under Increase Contrast);
a key light from the upper left with a shadow and a fill from the lower right, both fixed to the camera.

## RealityKit facts (measured in the spike, #192)

- 621 atoms, 1024 bonds and the cell hold 120 Hz on the reference Mac (worst frame 9.3 ms).
- One `MeshInstancesComponent` silently draws nothing past about 2 to 4 million triangles: instances go out in batches of
  at most 1 million (`CrystalMesh.batches`).
- `generateSphere` has 8 064 triangles; atoms use an icosphere of 1 280.
- `simd_quatf()` is the zero quaternion, not the identity.
- `OrthographicCameraComponent.scale` is the half-height of the view volume.
- On iPadOS a `RealityView` shows the device's own camera behind the scene unless its content's camera is `.virtual`; the view sets it.
- `RealityRenderer` has no default light; the view carries its own lights, so window and snapshot match.
- The camera stands 2 r + 0.1 from the centre (at least 2) with its far plane 2 r + 1 beyond (at least 10), r the scene's radius,
  so a long block or a slab is never clipped (#232). A slab's outline is drawn in place of the cell.

## Styles and the lens (#202)

`CrystalAppearance` holds the reader's two choices as plain data: the style and `perspective`. The files are in
`Sources/ShellCrystal/Styles/`. `CrystalPicture.image` draws any of them at any width and height with no window;
`CrystalStylePicker` and `CrystalPerspectiveToggle` are the controls both apps use; the picker takes the app's reason where
polyhedra are off, for its help and hint. `CrystalView` draws them with its second
initialiser, which takes a `CrystalCoordination` and an appearance; with a plain `CrystalScene` it draws ball and stick in parallel
projection as before.

- **Ball and stick**: the radii of the view as it was, every bond.
- **Space filling**: covalent radii (Cordero 2008) times one factor per structure, so that the closest pair of neighbours just
  touches, neighbours across the cell's faces included. The factor stays between 0.5 and 1.7. Two partly filled places that hold one
  atom at most between them (a split site) and lie closer than their radii do not count, nor do positions closer than half the sum
  of their radii; those balls overlap. The sizes are drawing data, not ionic or metallic radii.
- **Polyhedra**: the hull of the neighbours the app's bonds name. A place is a centre when it has at least four neighbours, they
  span a solid (the flat squares in CuO or PdO do not) and each is more electronegative (Pauling's scale, as pymatgen's periodic
  table carries it). Against groups 15 to 17 any other element is the cation (Mo in MoTe2), and one of them is a centre only among
  its own kind, as P in a phosphate. A bond between two cations that share an anion (Ca-P in apatite) makes no corner. Partly filled
  positions of one element that lie closer than a bond (1.4 Å; 1.05 Å for B, C and N) are one split atom and one corner at their
  middle; this style draws them as one ball there. So are positions of two anions, or two cations, within 0.8 Å. Places with more
  than eight neighbours (Sr in SrTiO3) stay balls without sticks unless the structure has no smaller polyhedron; with eight, as the
  bond table gives Ca in CaTiO3, they are solids. This style alone draws `CrystalCoordination.completed`, the cell with the corners
  that lie outside it. Without any polyhedron (`hasPolyhedra`) the control says so and ball and stick is drawn. Up to 160 polyhedra
  are glass, more are opaque, and the chip then names the atom inside the face.
- **Shared sites**: atoms on one position are one ball, one corner and one centre. The ball is cut into wedges by occupancy, the vacant
  part in grey; the wedges go round twice, so every element is in sight from every side.
  The legend then has a row for the grey.
- **Perspective** starts off: only in parallel projection do atom columns line up the way the pattern is indexed. The lens spans 30°
  on the pane's shorter side and stands where the crystal just fits. `CrystalViewpoint` gives the camera, the pointer and the symbols
  the same numbers.

The light is a studio around the camera (`CrystalStudio`): a soft key at the upper left, a rim strip behind on the right, a weak fill.
Each vertex carries how open it lies among the balls near it (the share of light spheres above its horizon block, cosine weighted, computed
once per layout) and how far back it is (rewritten for each turn); both read one small table that darkens the colour. No custom shader.
Balls get fewer triangles as the atoms grow in number: 5 120 up to 80 balls, 80 above 4 000.
