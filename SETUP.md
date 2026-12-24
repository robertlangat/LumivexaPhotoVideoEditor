# Developer guide

## How a picture is made

`PhotoRenderer.render(source, recipe, inputs)` is one pure function. The live camera, the editor preview, video frames and the full-size export all call it, which is why an export matches its preview. The recipe (`EditState`) is a small Codable value; the original file is never changed.

Order: repairs, beauty, makeup, light and colour, brushes, background, geometry, effects, overlays, frame, layers.

| Folder | What it holds |
|---|---|
| `App`, `Navigation`, `Views` | App entry, routing, home, projects, settings, onboarding |
| `Core`, `Components` | Design tokens, settings, sliders, layer canvas, pickers |
| `Models` | `EditState`, `CanvasDocument`, `History` |
| `RenderingEngine` | Metal kernels, geometry, effects, text, layers, photo renderer |
| `FilterEngine` | Colour maths, 3D lookup tables, filter library |
| `BeautyEngine`, `MakeupEngine` | Landmarks, masks, retouching, makeup |
| `AI` | Cut-outs, smart crop, object removal, upscaling, automatic correction |
| `Camera` | Capture session, live look, recorder |
| `PhotoEditor`, `CollageMaker`, `VideoEditor` | Editor screens |
| `Services` | Photo and video export, reverse, still clips |
| `Compression`, `TemplateEngine`, `StickerEngine`, `Storage`, `Advertisements` | As named |
| `Resources` | Filters, stickers, templates, sample pictures, model, documents |

Folders are synchronised with the Xcode project: add a file on disk and it is in the build. `Info.plist` and `App.xcconfig` live in `Config/`, and the tests in `LumivexaTests/` and `LumivexaUITests/`, because Xcode needs those outside the app folder.

## Add content

- **Filter:** add a line to `tools/build_filters.py` and run it. A test fails if a look is nearly identical to another.
- **Template:** add an object to `templates.json`, or an entry in `tools/build_templates.py`. Positions are fractions of the page.
- **Sticker:** put `stk_name.png` in `Resources/Stickers` and add it to `stickers.json`.
- **Collage layout:** extend `CollageLibrary`. A test checks that every layout fills the page without overlap.

Artwork scripts need Python 3 with `cairocffi`, `Pillow`, `resvg-py` and `scikit-image`.

## Translate

Text is gathered in `Localisation/Localizable.xcstrings` when you build. In Xcode, add a language under Project > Info > Localizations and translate the catalogue. Filter, sticker and template names are data and stay in English for now.

## Test switches

Debug builds accept `-uitest` (sample media instead of the photo picker, no ads), `-fresh` (clean start) and `-skipOnboarding`. Release builds ignore them.
