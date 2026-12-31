# The design check: canvas export beside the live screen

Load after a UI publish has passed the served check (`served-check.md`), and when writing a
change's `design-audit.md` (template: `${CLAUDE_PLUGIN_ROOT}/templates/spec/design-audit.md`).

The approved canvas is the visual spec. Rules (required, locked, options) still come from the
form definitions, not from the picture.

The type check, the tests and a live save can all pass on a screen that looks nothing like the
approved design, because none of them looks at layout (G-148). So a UI task is not done until its
design rows have been compared, element by element, at the same width as the design.

1. **The export.** A Design artifact in Claude is exported as one HTML page (*Share* › *Export* ›
   *HTML*) and unpacked into the build repo's `mockups/<name>/` with
   `node "${CLAUDE_PLUGIN_ROOT}/tools/unpack-artifact.mjs" <export.html> <dir>`: per frame,
   `NN-<title>.html` to serve and `NN-<title>.dc.html`, the source to cite. A canvas approved in
   standalone Claude Design keeps its old export, the *Project HTML* zip unzipped as it came. The
   change's design notes name it. This happens before the first build task.
2. **Serve it** with `node "${CLAUDE_PLUGIN_ROOT}/tools/serve-canvas.mjs" <dir> <port> [file]`
   (the `launch.json` entry in `${CLAUDE_PLUGIN_ROOT}/templates/launch.json` does the same from the
   preview pane); for an unpacked artifact, `[file]` is a frame's `.html` (the folder holds several
   `.dc.html`, which do not render alone). `window.BluestepUi.version` in the served page's console
   must be the design-system version the canvas was meant to draw with. The artboards render only
   near the view: jump with `getElementById('<n>')` and wait a moment before a screenshot.
3. **Read sizes from the export's source**, not from a picture: the `.dc.html` keeps every inline
   style, grid template and kit component name. On the live page and on the export,
   `${CLAUDE_PLUGIN_ROOT}/tools/computed-styles.js` (pasted in the console) prints size, padding,
   gap, font, colours, border, radius and shadow as JSON, so numbers are compared, not looks.
   - **Do not retype sizes from the canvas into the spec** (G-174). A later round can change them,
     and the build then follows the old numbers. In the spec, name the artboard and the lines of the
     export's source, and read the numbers there.
   - **A matching `font-weight` does not prove the text looks the same** (G-315): the browser reports
     the weight asked for, not the one it draws. Some of the fonts a site can choose load only at 400
     and 700, so a label at 500 draws as 400. On both pages, list the loaded weights with
     `[...document.fonts].filter(f => f.status === "loaded").map(f => f.family + " " + f.weight)`.
     A weight the live page does not have is a **Keep** with that reason, not **matched**.
4. **States on demand.** `${CLAUDE_PLUGIN_ROOT}/tools/fetch-wrapper.js` (pasted after the app has
   loaded) holds, empties, fails or refuses a GraphQL operation by name, to reach loading, empty,
   error and read-only states without another user. Test data only.
5. **One row per difference** in the change's `design-audit.md`, per artboard, both at 1440 px: what
   the canvas draws, what the build draws, and **Fix** or **Keep** with its reason. "Our call" alone
   is no reason for a look. Mark the header and menu rows **Keep** (G-228): BlueStep One draws them,
   not the component (unless the component is itself the header or the menu). The rows become the UI
   tasks' checklist and, after the fix-up publish, their done-when.
6. **Narrower than the canvas** (G-314). A canvas is drawn at one width, so column widths copied in px
   can break a narrower card: a table's one flexible column shrinks to nothing, or the last field is
   cut off. Give table columns a share of the card's width in %, with a minimum width on the table
   and sideways scroll on its wrapper. Let a row of fields wrap. Do not use `min()` with a percentage
   on a `<col>`: browsers may ignore it. Check each screen at about 700 px as well as at the
   canvas's width.
7. Every row has a verdict before the UI task's done-when is re-read and the task ticked.
