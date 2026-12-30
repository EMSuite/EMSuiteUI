# The canvas (`ShellCanvas`)

A picture to draw and measure on, by finger, Pencil or pointer, on iPad and Mac. It knows marks, not meanings: the app says what a line
measures and what is written beside it.

```swift
@State private var model = CanvasModel(image: CGSize(width: 2048, height: 2048), tool: .line, zoom: zoom)

PictureCanvas(model, fit: context.fit, clear: context.clear, label: { spoken($0) }, value: { "\(length($0)) nm" }) { geometry in
    Image(decorative: picture, scale: 1).resizable().canvasPlacement(geometry)   // drawn once in the pane and once in the loupe
} actions: { mark in
    Button("Copy", systemImage: "doc.on.doc") { copy(mark) }
}
```

`model.onChange` reports each finished change (`added`, `changed`, `removed`): the place for undo and saving. While a finger or the Pencil
works, nothing is reported; `model.touch.live` and `value` show the mark as it stands.

## Coordinates

Marks are in image pixels, x to the right and y down. **(0, 0) is the top left corner of the first pixel, so its centre is (0.5, 0.5).** An
app that counts from pixel centres subtracts 0.5 from both on the way out and adds it on the way in. Lengths and angles are the same.

`fit` is where the whole picture stands at 1x and what the zoom is about; `clear` is the part nothing lies over, where texts, buttons and
the loupe stay. Both are in the view's points, and nil means the whole view.

`covered` names what the app lays over that part after all, such as its zoom buttons, as frames in the same points. A mark's number and
buttons keep off it: beside a mark in that corner they stand on its other side, or along the cover.

The buttons beside a mark stop growing at the largest text size below the accessibility sizes, so that their symbols keep apart in 44 pt.

## Shapes

| Shape | Points | Drawn by |
|---|---|---|
| `spot` | the spot | a tap |
| `line` | its ends | a drag |
| `rectangle`, `ellipse` | two opposite corners (of the frame) | a drag |
| `outline` | its vertices | a freehand way round; closed, and thinned to a few vertices (below) |
| `angle` | first end, vertex, second end | a drag to the vertex, then a tap or a second drag. Until then the mark has two points |

A line can have a `width` in image pixels: the strip its profile averages over, half to each side. The canvas draws the strip's edges, which
move apart with the zoom, and leaves the inside free. The strip is no grip, and a text stands beside it, not in it. The app sets the width;
a new line has none.

A freehand outline keeps only the vertices it needs to stay within 1.5 pt of the way drawn, so that they serve as handles. Its sides then
move outward until it encloses the area that was drawn: for circles and ellipses of 10 to 200 pt radius the area is right to 0.5 %.

Two options for a picture whose box is a region, both off at first:

- `model.boxesAreSquare`: a rectangle or an ellipse is as wide as it is high, in image pixels, while it is drawn or a corner is dragged.
  Its side is the drag's longer axis; where the other axis has no room, the square moves into the picture. Its points are then the corner
  that stays and the one in hand. A box the app sets is left as it is.
- `model.boxesMoveByInside`: see the table.

## Touch

| Input | Does |
|---|---|
| One finger | Draws with the tool; takes the selected mark by a handle (22 pt reach). Without a tool it moves the picture, or the selected mark when it starts on its outline. Where handles stand close, as on a freehand outline or a small box, such a drag nearly always takes a handle and changes the shape. A loupe shows what the finger hides |
| One finger, the Pencil or a pointer inside the selected box, with `boxesMoveByInside` | Moves it, also with a tool in hand. A corner takes at most a third of the shorter side then, so a small box can still be moved |
| Two fingers | Zoom and move the picture; a mark the first finger had begun is dropped |
| Pencil | Draws, also while two fingers zoom. A hand that lies there when the Pencil lands does nothing until it lifts, except two contacts that moved 4 pt or more before: they count as fingers that zoom and go on. One contact that lands while the Pencil draws or moves the picture does nothing. Two that land then and move zoom, and a hand that touches after the stroke counts as a finger |
| Double tap or squeeze of the Pencil | What the person chose in Settings: the tool before, the tool down and up again (there is no eraser), or `model.onPalette` for the app's tools |
| Only Draw with Apple Pencil (Settings) | One finger does what it does without a tool |
| Tap | Selects the mark under it, or nothing; with `boxesMoveByInside` also the smallest box around it. With the spot tool it sets a spot, also inside the selected box |
| Double tap beside a mark | Fits the picture |
| Drag beside a mark that is not selected | Draws, or moves the picture; never the mark |
| Arrow keys, Delete, Escape | Move the selected mark by a pixel, delete it, give up half an angle |

VoiceOver has one element for each mark, with actions to move and delete it.

## How the Pencil is tested

The Simulator has no Pencil. Fingers and the Pencil reach the canvas as plain values (`CanvasEvent`), so `CanvasSeries` plays made-up
ones, each with the marks it must leave: a resting hand, a cancelled finger, a zoom during a stroke, estimated points corrected later, a
double tap, a squeeze. The step from the system's touches to these values is tested with stand-in touches. In a debug build
`-canvas.play <series>` plays one on screen (`Examples/CanvasLab`). **No real Pencil has been used.**
