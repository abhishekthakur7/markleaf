# MarkLeaf bug hunt, 2027-01-01

A review of the whole app at commit `45040d3` (release 0.1.1). It found 69 defects: 6 high, 39 medium and 24 low. None is a crash in ordinary use. The worst ones show wrong content for common Markdown, can hang the app on a hostile or unlucky image path, or break the README's promise about network use.

The findings are as they were found. The notes under them say what has been fixed since.

> **Fixed since, in the commit that adds this file.** All six high findings (E1 in part) and all 39 medium ones (I3 in part), along with five low ones in the same lines: P10, S5, S6 and A2, and R9 in part. Each fixed entry below says what changed and what is left. Open are 19 low findings and what is left of E1, I3 and R9. The full check (`Scripts/check.sh`) passes: 82, 12 and 25 tests in the three bundles, no warnings. None of the fixes was looked at in the running app.

## How this was done

1. **Mapping.** Five Sonnet 5.6 agents (medium effort) each read one area in full and reported how it is wired, its state machines and its fragile spots: the parser, the editor pane and scrolling, rendering and highlighting, embeds, and the app target.
2. **Hunting.** Ten Opus 5.6 agents (low effort) each took one slice with the map and the leads for it. Each finding had to name a concrete input or step sequence and trace it through the code.
3. **Checking.** I ran the parser claims in a throwaway test (since deleted) and read the code behind the most serious other findings.

Each finding carries one of three labels:

| Label | Meaning |
|---|---|
| **Reproduced** | I ran the input against the built package and saw the wrong result. |
| **Code read** | I read the code and the mechanism is as described. I did not run it in the app. |
| **Agent trace** | A hunter traced it through the code. I have not checked it independently. Where the hunter rated it less than certain, the entry says so. |

Paths are relative to `Sources/`. Line numbers are as of `45040d3`.

## Fix these first

| # | Finding | Why first |
|---|---|---|
| P1 | A paragraph directly above a table disappears | Silent loss of visible content for common Markdown |
| R1 | Tabs in code blocks are nearly invisible, and later ones wrap the line | Every tab-indented Go, Makefile or C snippet |
| E2 | A Mermaid diagram can contact the network when a document opens | Breaks the README's statement on network use |
| E1 | An image path to a device, pipe or undownloaded iCloud file can hang the app | Main-thread blocking read with no way out |
| D3 | ⌘S on an unedited document can overwrite newer content | One deliberate click from data loss, and always rewrites the file |
| H1 | `<style…` and `<script…` match by prefix in XML | Wrong colours for the rest of the block in ordinary XML |
| P5 | A pasted log followed by `---` takes seconds to minutes to parse | 3,000 lines took 23.5 s in a debug build |
| I1 | A picture or table keeps old content after its link definition changes | Wrong content until the file is reloaded |
| D1 | A stale flag can discard edits unasked and then block every open | Rare, but the session cannot recover without a restart |
| R2 | Inline code ending in an emoji shows missing-glyph boxes | Wrong content shown |

## The app in brief

Three targets:

- **`MarkdownCore`** parses GFM with cmark-gfm into a flat list of leaf `Block`s. Each has a UTF-16 range, the syntax ranges to hide, inline spans and its list and quote placement. `MarkdownParser.reparse` updates that list after one text replacement by re-parsing a window of top-level nodes and splicing. When it cannot, it either parses everything (up to 100,000 UTF-16 units) or returns a *provisional* document with the touched blocks missing, which `LiveParse` corrects in the background.
- **`MarkdownEditor`** keeps the raw Markdown in a TextKit 2 text storage and styles each line on demand (`MarkdownPane` → `LineStyler` → `ParagraphRenderer`). There are three modes: `.read` (syntax hidden), `.live` (syntax hidden except in the block holding the caret) and `.source`. Documents over 75,000 lines are edited in a split: a `.source` pane beside a preview pane that `PreviewSynchronizer` feeds in 150 ms batches. Embeds (`EmbedStore`) replace a block with an attachment that hosts a view: pictures, video, YouTube, Mermaid diagrams, tables. Because TextKit 2 lays out only what is near the view, `TextViewport` keeps its own line-height table (`LineHeights`) and scroller, anchors the reading place by character offset, and `LineReleaser` drops the layout of distant lines.
- **`MarkLeaf`** is a single-window SwiftUI app with no `NSDocument`, autosave, file watching or Save As. `AppDelegate` owns `AppModel`, which owns `AppSettings` and one `DocumentSession`. The session owns the one `DocumentViewController` and the `DocumentFile`, and runs the open, save and close prompts. Two designs, Native and Editorial, each lay out the whole window around the same controller view.

---

## Parser (`MarkdownCore/Parsing`)

### P1 — A paragraph directly above a table disappears
**High · Reproduced** · `Parsing/SyntaxNode.swift:61-63`, `Parsing/BlockBuilder.swift:79`

> **Fixed.** `NodeStream` gives the split-off paragraph its real text and position before inline parsing and moves the table's start to its header row; the pair is reparsed as one unit. Rerun of the trigger gives a paragraph block and a table block. Left as cmark parses it: a `[a]: /b` line at the top of such a paragraph shows as text and defines no link.

- **Trigger:** a sentence with no blank line before a table.
  ```
  Here are the results:
  | a | b |
  |---|---|
  | 1 | 2 |
  ```
- **What happens:** the parse gives one `.table` block whose range covers all four lines, and no paragraph block. cmark splits the paragraph and inserts a new paragraph node with no source position, so `SyntaxNode.range` is `nil` and the block is dropped. The table keeps the original paragraph's start line. In read mode the table attachment replaces the whole block, so the sentence is not shown at all. The same happens inside list items.
- **Fix:** when a positionless paragraph precedes a table, give the lines above the header row to the paragraph and start the table at the header.

### P2 — Multi-line HTML blocks end one line early
**Medium · Reproduced** (the range); the effect on incremental parsing is an agent trace · `Parsing/BlockExtents.swift:10-27`, `Parsing/LinkDefinitionScan.swift:72-73`

> **Fixed.** An HTML block's last line now comes from the number of lines in its text, so the closing line is part of the block and partial reparses work again in such documents.

- **Trigger:** `<!--\nnote\n-->\n\ntext`, or `<!-- a\nb -->`. Also `<pre>`, `<script>` and `<style>` blocks.
- **What happens:** the `.html` block covers `<!--\nnote\n` and the closing `-->` line belongs to no block, so it is drawn as body text. When the orphaned line is more than bare markers (`b -->`, `</pre>`), `LinkDefinitionScan` counts it as an unaccounted line and gives up tracking definitions. `PartialReparse` then refuses every partial reparse, so each keystroke anywhere in that document costs a full parse.
- **Fix:** in `BlockExtents`, extend an HTML block of types 1–5 by one line when the end marker is on the next line.

### P3 — Strikethrough across a line break is ignored
**Medium · Reproduced** · `Parsing/NodeReader.swift:161-163`, `Parsing/InlinePositions.swift:46-59`

> **Fixed.** The closing line is taken from the last thing inside the strikethrough.

- **Trigger:** `~~gone\nhere~~ x`
- **What happens:** no span and no hidden ranges: the text is not struck through and both `~~` stay visible. The single-line form works. cmark's strikethrough extension sets the end column but not the end line, so the computed end falls short and the containment check fails.
- **Fix:** for strikethrough, take the end from the last child's end plus the delimiter length.

### P4 — A table cell containing only `^` shows as empty
**Medium · Reproduced** · `Parsing/NodeStream.swift:39-40`

> **Fixed.** `CMARK_OPT_TABLE_SPANS` is no longer passed.

- **Trigger:** `| Op | Meaning |\n|---|---|\n| ^ | XOR |`
- **What happens:** the row parses as `["", "XOR"]`. `CMARK_OPT_TABLE_SPANS` reads `^` as a rowspan marker, but `TableContent` has no spans, so the character is simply lost. The code comment shows this is known.
- **Fix:** drop `CMARK_OPT_TABLE_SPANS`; nothing uses span data.

### P5 — Quadratic parse for a long block that starts with `[` and is underlined
**Medium · Reproduced** · `Parsing/HeadingTitle.swift:42-47`

> **Fixed.** The title starts where `InlinePositions` already puts the block's own text, and the parse per line prefix is gone. The 3,000-line case is in a two-case test that runs in under a second.

- **Trigger:** several thousand consecutive lines such as `[12:00:01] message`, followed directly by `---`.
- **What happens:** the run is one setext heading starting with `[`, and the title scan runs a full parse on every line prefix. 3,000 such lines took 23.5 s to parse; the same lines without the bracket took 0.014 s (debug build). It repeats whenever the block is reparsed, and a mode switch with an outdated parse runs it on the main thread.
- **Fix:** use `LeadingLinkDefinitions.lineCount`, which is linear and already used by `InlinePositions`.

### P8 — Backslash escapes show their backslash in read mode
**Medium · Reproduced** · `Parsing/NodeReader.swift:138-155`

> **Fixed.** Escaping backslashes in paragraph and heading text are hidden, outside code spans, inline HTML and `<…>` autolinks. Left: entities such as `&amp;` still show raw in paragraphs, and the backslash of a hard line break still shows.

- **Trigger:** `5 \* 3` or `snake\_case`
- **What happens:** the paragraph has no hidden ranges, so the reader sees the backslashes. Entities such as `&amp;` also stay raw in paragraphs, although table cells decode them.
- **Fix:** add hidden ranges for a backslash before escapable punctuation, outside code.

### P6 — The last line of an unclosed fence can be mistaken for its closer
**Low · Reproduced** (shorter-fence form) · `Parsing/NodeReader.swift:189-195`

- **Trigger:** an unclosed fence ending the file whose last line is a shorter fence (four backticks opened, three on the last line), a fence indented four spaces, or a fence behind a `>` when the block is not in a quote.
- **What happens:** `isClosingFence` checks only for a run of three or more. The last line is hidden and cut from `contentRange`, though cmark treats it as code.
- **Fix:** compare with the opener's run length and apply the three-space indent limit.

### P7 — Indented code keeps trailing blank lines
**Low · Reproduced** · `Parsing/BlockExtents.swift:17-19`

- **Trigger:** `    code\n\n\n\ntext`
- **What happens:** the block and its `contentRange` are `"    code\n\n\n"`: only one of the three blank lines is removed. The code box is probably too tall.
- **Fix:** for unfenced code, move the last line back over all blank lines.

### P9 — A NUL byte shifts inline ranges on its line
**Low · Reproduced** · `Parsing/LineIndex.swift:48-50`, `Parsing/InlinePositions.swift:61-73`

- **Trigger:** `a<NUL>b **c** d`
- **What happens:** the hidden ranges come out as `c*` and ` d` instead of the two `**`. cmark swaps the NUL for three bytes, so later columns are two too high. Nothing traps.
- **Fix:** replace NUL with a one-byte placeholder in the bytes given to cmark.

### P10 — An outline title includes a link definition inside a list item
**Low · Agent trace** · `Parsing/HeadingTitle.swift:44`

> **Fixed.** Cured by the P5 change.

- **Trigger:** `- [a]: /b\n  Title\n  ===`
- **What happens:** the prefix parses to a lone list-marker paragraph, so the scan never finds an empty prefix and the outline lists "[a]: /b Title".
- **Fix:** the same change as P5.

### P11 — A U+FEFF at the start of a line makes a partial parse differ from a full one
**Low · Agent trace** · `Reparsing/PartialReparse.swift:86-94`

- **Trigger:** two BOM-prefixed files joined: `# A\n\n\u{FEFF}# B\n\ntext\n`, then an edit to `text`.
- **What happens:** cmark skips a BOM only on line 0. The partial window starts at that block, so the line becomes a heading until the next full parse.
- **Fix:** start the window with a blank line when its text begins with U+FEFF and it is not the start of the document.

---

## State after an edit (`MarkdownCore/Reparsing`, `LiveParse`, `EmbedStore`, `TextViewport`)

### I1 — A picture or table keeps its old content when its link definition changes
**Medium · Code read** · `MarkdownEditor/Embeds/EmbedStore.swift:166-178, 191-192`

> **Fixed.** An attachment is reused only when its Markdown and what that resolves to both match.

- **Trigger:** `![a][ref]` with `[ref]: one.png` below; change `one` to `two`. Or type a new definition character by character under an image that uses it.
- **What happens:** attachments are reused through `Spare`, keyed only by the block's source text. The block `![a][ref]` has not changed, so the attachment for the old URL comes back. `update(for:text:)` uses the same key, so switching modes does not help; only reloading the file does. A table cell `[x][ref]` is affected the same way.
- **Fix:** key reuse on the source plus the resolved `block.kind`.

### I2 — Heights of inserted lines are estimated from the parse made before the edit, and never corrected
**Medium · Agent trace** (three hunters reached this independently) · `MarkdownEditor/Pane/MarkdownPane.swift:430` before `:437`, `:147-153`

> **Fixed.** The parse runs before line heights are estimated, in the storage delegate and in `apply`, and lines whose blocks changed shape are estimated again, also after a background correction.

- **Trigger:** paste a long document with pictures, tables and code into an empty one in live mode. Or type an unclosed fence near the top of a long document.
- **What happens:** `viewport.textDidChange` estimates the new lines while `parse.document` is still the old one. A picture counts as one text line instead of about 300 pt, and lines that land in an old table's range get height 0. Estimates are redone only on a width, style or source-mode change, so the scroller's size and position stay wrong and drift while scrolling.
- **Fix:** update line lengths at once, then re-estimate `reparse.changedRange` after the new document is in place.

### I3 — In documents over 100,000 units, typing just below an embed destroys and recreates it
**Medium · Agent trace** · `MarkdownCore/Reparsing/Reparse.swift:58, 67-70`, `MarkdownEditor/Embeds/EmbedStore.swift:81-82`

> **Partly fixed.** The store sets aside attachments whose blocks a provisional document leaves out and hands them back when the full parse returns them. Left: a playing video still stops, because its block is drawn as source until the correction arrives. Not counting a block that ends with a line end exactly at the change as touched, in `Reparse.provisional`, kept it playing in a probe; that change is not made.

- **Trigger:** a large document edited where a partial parse is refused (near reference definitions, for example). Put the caret at the start of the line after a video, table or diagram and type.
- **What happens:** the provisional document counts the embed ending exactly at the caret as touched and leaves it out. The store discards its attachment, and the background correction makes a new one. A playing video stops and a diagram renders again.
- **Fix:** keep dropped entries as spares until the document is no longer provisional.

### I4 — After a background correction, the blank line below a changed block keeps its old gap
**Low · Agent trace, rated likely** · `MarkdownCore/Reparsing/Reparse.swift:18, 69`, `MarkdownEditor/Rendering/LinePlace.swift:101-104`

- **Trigger:** in a large document that only allows full parses, type `# ` in front of a paragraph followed by a blank line.
- **What happens:** the blank line carries the gap to the next block, and that gap differs between a heading and a paragraph. The provisional and correction paths end the changed range at the block, so the blank line is not redrawn.
- **Fix:** have `rangeWithSpacing` extend the end over the line that follows a block.

### I5 — A provisional parse handed to the split preview is never corrected
**Low · Agent trace** (three hunters) · `MarkdownEditor/Document/PreviewSynchronizer.swift:27-28, 49-56`, `MarkdownEditor/Pane/LiveParse.swift:27-31`

- **Trigger:** live editing grows a document past 75,000 lines. Make a far-reaching edit, then switch to reading and back to editing before the background parse finishes, then to reading again without typing.
- **What happens:** the preview copies the provisional document and has no settle task. Going back to reading returns that copy and cancels the primary pane's correction, so the missing blocks stay unstyled until the next edit.
- **Fix:** have `LiveParse.replace(with:)` start settling when it is given a provisional document.

---

## Scrolling, modes and the split preview (`MarkdownEditor/Scrolling`, `Document`, `Pane`)

### S1 — Switching between reading and editing loses the place inside a tall line or embed
**Medium · Code read** · `MarkdownEditor/Document/DocumentViewController.swift:152, 166`, `MarkdownEditor/Scrolling/TextViewport.swift:85-87`

> **Fixed.** Toggling keeps the top line and how far into it the view was, in both panes, and the preview's scroll sync passes the same proportion.

- **Trigger:** scroll halfway down a tall table, a diagram or a long wrapped paragraph and press ⌘E.
- **What happens:** `present` keeps only `currentTopLineOffset`, the start of the line, and ends with `scrollToCharacter(anchor)`, which restores with distance 0. That overrides the exact place `setMode` had just kept. The view jumps to the top of the line; a table taller than the window can jump by more than a screen. The existing test starts from a line start, so it does not catch this.
- **Fix:** on the live↔read path rely on `setMode`'s `keepPlace`, and use the offset-only scroll only when the split is shown or hidden.

### S2 — Dragging the scroll knob to the bottom goes to the start of the last line
**Medium · Code read** · `MarkdownEditor/Scrolling/TextViewport.swift:377-379`

> **Fixed.** Value 1 aims past the last line so the clamp stops at the real end, and each knob move measures the last screenful first.

- **Trigger:** a document whose last source line renders taller than the view (a long unwrapped paragraph, a tall final picture). Drag the knob to the bottom.
- **What happens:** at value 1 the code restores `ScrollAnchor(offset: length - 1, distance: 0)`, which targets the top of the line holding that offset. The view stops at the top of the last line; in a one-paragraph document that is the top of the document. At 0.999 the knob is near the real end, then it snaps back at 1.
- **Fix:** at 1, scroll to the bottom of the last line and let the clamp limit it.

### S3 — After a paste that scrolls the source, the preview lands in the wrong place and stays there
**Medium · Agent trace** (two hunters; only documents over 75,000 lines) · `MarkdownEditor/Document/PreviewSynchronizer.swift:40-45, 59-69`

> **Fixed.** Scroll sync is held while edits are pending and run once after they are replayed.

- **Trigger:** in split editing, paste more than a screenful, so the source scrolls to the end of the paste.
- **What happens:** `syncScroll` passes the source's new offset to a preview that still holds the old text. When the edit is replayed, `keepPlace` shifts that anchor by the paste length again. `drain` never syncs afterwards, so the panes disagree until the source next scrolls.
- **Fix:** hold scroll sync while edits are pending and sync once after `drain`.

### S4 — Several edits replayed together lose the preview's place
**Medium · Agent trace, rated likely** · `MarkdownEditor/Pane/MarkdownPane.swift:147-151`, `MarkdownEditor/Scrolling/TextViewport.swift:173-179`

> **Fixed.** The cause was not as written here: replayed edits are not merged, but AppKit's Replace All makes the source record one edit from the first match to the last. The kept place now follows each replayed edit and stays on the same line inside a merged one. With a changed line count the place is approximate.

- **Trigger:** in split editing, Replace All with matches above and below the preview's top line.
- **What happens:** the batch reaches the storage delegate as one change spanning the first to the last edit. That range straddles the kept offset, so it is not shifted at all and the preview moves by the total length change above it. Separately, `keepPlace` puts back a `resizeAnchor` that the text change had just cleared.
- **Fix:** shift the kept anchor through each `TextEdit` in order, and do not restore a `resizeAnchor` the change cleared.

### S7 — In reading, Find steps to matches that cannot be seen
**Medium · Agent trace, rated likely** · `MarkdownEditor/Pane/MarkdownPane.swift:136-140, 350`

> **Fixed.** While the find bar is open, a match in hidden syntax or in a block drawn as an embed shows its block's source, in reading and live modes. Left: ⌘G with the bar closed still lands on an invisible match.

- **Trigger:** in reading, ⌘F for a word inside a rendered table or only in a link's URL, then ⌘G.
- **What happens:** the finder searches the raw Markdown. In `.read` nothing is revealed, and a table is one attachment whose other lines have no height, so the match is counted and stepped to with nothing to highlight. One run in the app settles how AppKit draws it.
- **Fix:** reveal the block holding the current match while the find bar is open, or highlight the whole embed.

### S5 — Leaving split editing discards scrolling done while the preview catches up
**Low · Code read** · `MarkdownEditor/Document/DocumentViewController.swift:152, 160, 166`

> **Fixed.** The place is read after the preview has caught up.

- **Trigger:** in a large document make a far-reaching edit, press ⌘E, and scroll or click an outline heading while the reparse runs.
- **What happens:** `anchor` is read before `await synchronizer?.finish()` and used after it, so the jump is undone. No text is lost.
- **Fix:** read the anchor after `finish()` returns.

### S6 — Pasting at the very start of the source scrolls the preview past the new lines
**Low · Agent trace** · `MarkdownEditor/Scrolling/TextViewport.swift:177-178`

> **Fixed.** Cured by the S4 change.

- **Trigger:** split editing with both panes at the top; paste `# Title\n\n` at offset 0.
- **What happens:** the anchor at offset 0 is shifted past the insertion, so the new title is hidden above the preview's top.
- **Fix:** do not move an anchor at offset 0 when the view is at the top.

---

## Rendering (`MarkdownEditor/Rendering`, `Style`)

### R1 — The first tab in code is almost invisible, and later tabs wrap the line
**High · Code read** (nothing in `Sources` sets `tabStops` or `defaultTabInterval`; the hunter measured the widths in a standalone TextKit script) · `MarkdownEditor/Rendering/ParagraphRenderer.swift:99, 241-243`

> **Fixed.** `TextStyle.setTabStops(of:)` puts a stop every four code-font characters from where the code text starts, with no limit; applied to source-mode lines and code-styled blocks (HTML blocks shown as text included). Left: a tab partly used up by a `>` or list indentation advances a full stop, and the off-screen height estimate still counts a tab as one character.

- **Trigger:** a fenced block with tab-indented code, in read or live mode.
- **What happens:** the paragraph keeps AppKit's default tab stops, every 28 pt from the container edge. Code text starts at 20.25 pt (Native) or 26 pt (Editorial), so the first tab is 7.8 pt or 2 pt wide and a one-tab body looks unindented. There are only 12 default stops, so a tab past about 336 pt moves the rest of the line to a new line; source mode has that second problem too.
- **Fix:** for code and source, clear `tabStops` and set `defaultTabInterval` to a multiple of the code font's character width, measured from the text start.

### R2 — Inline code ending in an emoji shows missing-glyph boxes
**Medium · Code read** (the hunter saw the boxes in a standalone CoreText script) · `MarkdownEditor/Rendering/ParagraphRenderer.swift:169-171`

> **Fixed.** The padding covers the whole composed character, and the same one-unit kerning in `hangLeadingSyntax` is fixed.

- **Trigger:** `` Use `🎉` here ``
- **What happens:** `.kern` is added to one UTF-16 unit at `upperBound - 1`, the low half of the surrogate pair. That splits the attribute run inside the character and CoreText draws two fallback glyphs.
- **Fix:** widen the kerned range with `rangeOfComposedCharacterSequence(at:)`.

### R3 — `>` stays visible on empty quote lines at the edge of a quote
**Medium · Agent trace** · `MarkdownEditor/Rendering/LinePlace.swift:47-48, 54-56`, `MarkdownEditor/Rendering/ParagraphRenderer.swift:70-82`

> **Fixed.** `LinePlace` reads the text, so a line of quote markers or a definition inside a quote keeps the bar and indent, and an empty line at a quote's edge is as tall as one inside.

- **Trigger:** `>\n> text`, or `> text\n>\n\nNext`, in read mode.
- **What happens:** the empty `>` line belongs to no block, and bars are returned only when the blocks on both sides share a quote. At the edge of a quote it renders as body text with a literal `>`. A line such as `> [a]: url` between quoted blocks computes its bars and then drops them.
- **Fix:** recognise a marker-only line whether or not bars are shared, taking its depth from either neighbour.

### R4 — Setext headings leave a blank heading-height line below the title
**Medium · Agent trace** (measured by the hunter; may be a deliberate trade so that reveal does not move text) · `MarkdownEditor/Rendering/ParagraphRenderer.swift:98-100, 138-143`

> **Fixed.** A heading line after the first with nothing visible takes no height unless the caret is in the heading, the estimate agrees, and a quote's bar ends on the title line.

- **Trigger:** `Title\n=====\n\nText` in read mode.
- **What happens:** the underline is hidden but its line keeps the heading's minimum line height: about 43 pt (Native) or 60 pt (Editorial) of blank space at H1 that `# Title` does not have.
- **Fix:** when syntax is not shown, collapse a heading line whose whole content is hidden.

### R5 — Right-to-left lists and quotes: markers sit on the far left, away from the text
**Medium · Agent trace** · `MarkdownEditor/Rendering/DecoratedLayoutFragment.swift:102, 125`

> **Fixed.** Direction is set per block from its first strong character, and bars, markers, indent and checkbox hit areas are mirrored. Code, tables, media and HTML stay left-to-right. Left: a new empty item in a right-to-left list and a picture in one keep the bullet on the left, and rules are not mirrored.

- **Trigger:** `- مرحبا\n  - بالعالم`
- **What happens:** natural writing direction right-aligns the text, while bullets, checkboxes and quote bars are drawn from `page.minX`. Nesting levels also look alike.
- **Fix:** resolve direction per block, then mirror indents and decorations.

### R6 — Emphasis is invisible in Editorial quotes
**Medium · Agent trace** · `MarkdownEditor/Rendering/ParagraphRenderer.swift:319-320`, `MarkdownEditor/Style/Editorial/EditorialDesign.swift:73-82`

> **Fixed.** Emphasis inside italic text is set upright; strong keeps the surrounding slant.

- **Trigger:** `> This is *important* here` in Editorial, read mode.
- **What happens:** the quote font is already italic, adding italic returns the same font, and the asterisks are hidden. The same applies to H3 with a serif heading face and to H5 and H6.
- **Fix:** turn italic off when the surrounding style is already italic.

### R7 — Code box padding is missing at the document's edges
**Low · Agent trace, rated likely** · `MarkdownEditor/Rendering/ParagraphRenderer.swift:259-264`

- **Trigger:** a document starting with indented code, or ending in indented code or an unclosed fence with no final newline.
- **What happens:** the padding is paragraph spacing, which TextKit drops before the first paragraph and after a last one with no line end.
- **Fix:** give edge lines real height instead of spacing.

### R8 — `#<tab>Title` is indented
**Low · Agent trace** · `MarkdownEditor/Rendering/ParagraphRenderer.swift:145-149`

- **What happens:** hidden tabs become em spaces only in the nesting syntax of nested blocks. A tab after the heading marker still advances to the next tab stop, so the title starts at 28 pt.
- **Fix:** replace tabs in every hidden range.

### R9 — Two adjacent quotes are treated as one
**Low · Agent trace** · `MarkdownEditor/Rendering/Nesting.swift:58-64`

> **Partly fixed.** The two quotes' bars end and start properly. Left: the gap between them is still the paragraph margin, which `BlockSpacing` decides.

- **Trigger:** `> a\n\n> b`
- **What happens:** quotes have no identity, so the gap uses the paragraph margin instead of the quote margin and the facing bar ends lose their inset.
- **Fix:** give quotes an identity in the parsed block.

---

## Code highlighting (`MarkdownEditor/Highlighting`)

The hunter found no hang, out-of-bounds read, order-dependent result or stale cache in the lexer. The defects are all wrong colouring.

### H1 — `<style…` and `<script…` match by prefix, so ordinary XML turns into CSS or JavaScript
**High · Code read** · `MarkdownEditor/Highlighting/CodeLanguages.swift:253-254`

> **Fixed.** `script` and `style` count only as whole tag names, the opening tag is lexed as a tag, and a self-closing tag opens no body. `xml` blocks no longer switch to JavaScript or CSS at all; `html`, `htm`, `xhtml` and `svg` still do. Left as before: tags in capitals, and `</script >` with a space.

- **Trigger:** an `xml` block containing `<styleUrl>#road</styleUrl>` (KML), or Maven's `<scriptSourceDirectory>`, `<styles>`, `<styleSheet>`.
- **What happens:** the regions open on the bare text `<style` and `<script` with no check of the next character, and the `html` language is shared with `xml`, `xhtml` and `svg`. `</styleUrl>` does not match `</style>`, so a CSS frame stays open to the end of the block. No later tag gets tag colours, and `/*` in text such as `image/*` opens a comment.
- **Fix:** require a non-name character after the tag name, handle `/>`, and do not switch language for `xml`.

### H2 — Single-quoted strings in `json5` are not strings
**Medium · Code read** · `MarkdownEditor/Highlighting/CodeLanguages.swift:118-124`

> **Fixed.** A `/` after `return`, `typeof`, `case` and similar keywords starts a regex, unless the word is a property name. `in` and `of` are left out on purpose, as prose in JSX follows them more often than a regex does.

- **Trigger:** a `json5` block with `include: ['**/*.ts']` or `'packages/*'`.
- **What happens:** the JSON language, shared by `json`, `jsonc` and `json5`, has regions only for `"`, `//` and `/*`. The `/*` inside the single-quoted glob opens a block comment that runs to the end of the block, and `'https://…'` greys the rest of its line.
- **Fix:** add a single-quote string region.

### H3 — A `//` or an unquoted path swallows `</script>`
**Medium · Agent trace** · `MarkdownEditor/Highlighting/CodeLanguages.swift:253, 104`, `MarkdownEditor/Highlighting/CodeLexer.swift:241-257`

> **Fixed,** with H1: the body is a binding region that only its own end tag ends, so all three triggers close where they should.

- **Trigger:** in `html`: `<script src=//cdn.example.com/a.js></script>`, `<script src=/app.js></script>`, or `<script>init() // start</script>`.
- **What happens:** JavaScript starts right after `<script`, so the attributes are lexed as JavaScript. A line comment or a regex literal then takes the close tag, and the HTML below is coloured as JavaScript.
- **Fix:** read the opening tag as a tag up to `>`, and make the script and style bodies binding regions.

### H4 — A regex after `return` that contains a backtick opens a multi-line template
**Medium · Agent trace** · `MarkdownEditor/Highlighting/CodeRegion.swift:141-145`

> **Fixed.** JSON, JSONC and JSON5 treat `'…'` as a string.

- **Trigger:** in `js` or `ts`: ``return /^`{3}/.test(line)``
- **What happens:** the character before `/` is a letter, so no regex opens. The backtick then opens a template that spans lines, and everything to the next backtick is a string.
- **Fix:** when the previous character ends a word, accept keywords such as `return`, `typeof`, `case`, `in`, `of`, `yield`, `await`.

### H5 — Shell `#` after `=`, `:` or `,` is taken for a comment
**Low · Agent trace** (the hunter confirmed bash's own behaviour by running it) · `MarkdownEditor/Highlighting/CodeRegion.swift:198-200`

- **Trigger:** in `bash`: `tmux set -g status-style bg=#333,fg=#fff`
- **What happens:** the rest of the line turns grey. YAML shares the helper, so `a=#b` greys there too.
- **Fix:** before `#`, accept only blanks and real shell metacharacters.

### H6 — Swift `#"""#` opens a multi-line string
**Low · Agent trace** · `MarkdownEditor/Highlighting/CodeLanguages.swift:31`, `MarkdownEditor/Highlighting/CodeRegion.swift:167-171`

- **What happens:** the multi-line raw region is tried first and sees three quotes, so the following lines are string-coloured.
- **Fix:** reject the multi-line opening when a closing `"#` completes on the same line.

### H7 — Pandoc-style info strings get no colour
**Low · Agent trace** · `MarkdownEditor/Highlighting/CodeLanguages.swift:11-13`

- **Trigger:** a fence opened with `{.python}` or `{python}`.
- **What happens:** the tag is cut at the first `{`, leaving an empty name. Whether to support this is a product choice.
- **Fix:** strip a leading `{` and `.` before the lookup.

---

## Embeds (`MarkdownEditor/Embeds`)

### E1 — An image path can hang the whole app
**High · Code read** (the hunter confirmed that reading the named device blocks) · `MarkdownEditor/Embeds/Media/ImageFile.swift:30-33`, reached from `Media/ImageAttachment.swift:23, 28`

> **Partly fixed.** `URL.mayBeRead` checks with `stat` that a local path is an ordinary file before any image or video read opens it, so devices, pipes and directories show the "Could not load" notice. Still able to block the main thread: a stalled network volume, a picture in iCloud Drive that is not downloaded (`stat` flags these with `SF_DATALESS`, so refusing them is one more condition once the notice wording is decided), and a large JPEG with no end marker, which the cut-short check reads in full.

- **Trigger:** `![](/dev/cu.Bluetooth-Incoming-Port)`, a named pipe, a stalled network volume, and probably a picture in iCloud Drive that is not downloaded.
- **What happens:** styling a line prepares the attachment, which measures the picture on the main thread. `isCutShort` opens the path with `FileHandle` and reads 8 bytes with no check that it is a regular file. Look-ahead prepares attachments too, so the picture need not be on screen.
- **Fix:** refuse anything that is not a regular file, and measure off the main thread, reporting the size through `onChange`.

### E2 — A Mermaid diagram can make network requests as soon as a document opens
**High (privacy) · Code read** for the missing protections; the request itself is an agent trace through the bundled Mermaid code and was not observed on the wire · `MarkdownEditor/Embeds/Diagram/MermaidPage.swift:12-18`, `MarkdownEditor/Web/diagram.html`

> **Fixed.** Now observed: before the fix the image node, an `<img>` in a label and `url()` in `themeCSS` each connected to a local listener. The page is cut off by a Content-Security-Policy response header (`default-src 'none'; script-src markleaf:; style-src 'unsafe-inline'; img-src data:; base-uri 'none'; form-action 'none'`), a content rule list that blocks all but `markleaf:` and `data:`, and a navigation policy that allows only the first load. A diagram naming a remote image renders at once without it. Not observed either way: DNS lookups.

- **Trigger:**
  ````
  ```mermaid
  flowchart TD
    A@{ img: "https://example.com/beacon.png", label: "x" } --> B
  ```
  ````
- **What happens:** the web view has no Content-Security-Policy, no content rule list and no navigation policy. The hunter reports that Mermaid's image node loads its `img` address whatever the `securityLevel`. The README says the app uses the network only for video and shows pictures only from files on this Mac; a tracking pixel in a diagram breaks that. HTML labels with `<img>` and `themeCSS` `url()` values look open as well.
- **Fix:** add a CSP to `diagram.html` allowing only `markleaf:`, `data:` and inline content, backed by a `WKContentRuleList` that blocks http(s).

### E3 — One stalled render blocks every diagram
**Medium · Agent trace, rated likely** (the missing timeout is certain) · `MarkdownEditor/Embeds/Diagram/DiagramRenderer.swift:69, 77-84`, `Diagram/MermaidPage.swift:33-45`

> **Fixed.** Each page load and render has a 30 s deadline, after which the page is closed and the queue moves on. A source that overruns twice is shown as source.

- **Trigger:** the E2 snippet with a server that accepts the connection and then stalls.
- **What happens:** the render never returns, `OneAtATime` never releases its turn, and `DiagramRenderer.shared` serves the whole app. Later diagrams stay as blank placeholders, and the idle teardown cannot run while a render is active.
- **Fix:** give each render a deadline that drops the page and fails that render. Fixing E2 removes this trigger.

### E4 — Mermaid inside a blockquote never renders
**Medium · Agent trace** · `MarkdownEditor/Embeds/Diagram/MermaidEmbedProvider.swift:13-15`

> **Fixed.** Mermaid is given the code without quote markers, list indentation and the fence's own indent. Left: a tab directly after `>` is kept whole.

- **Trigger:** a `mermaid` fence with each line prefixed by `> `.
- **What happens:** `contentRange` covers whole lines, so Mermaid receives the `>` prefixes, cannot recognise the diagram, and the block stays as source.
- **Fix:** remove the block's `hiddenRanges` from the content before making the attachment.

### E5 — A diagram that fails once stays as source
**Medium · Agent trace** · `MarkdownEditor/Embeds/Diagram/DiagramAttachment.swift:25-28`, `Embeds/EmbedStore.swift:99`

> **Fixed.** Only source Mermaid cannot draw marks the block unavailable. A renderer failure is retried once on a fresh page and again when the diagram next comes into view, no sooner than 5 s later.

- **Trigger:** the web content process dies during a diagram's first render.
- **What happens:** every error becomes `nil`, so a crash looks like a syntax error. Nothing resets `isUnavailable`, and `attachment(forBlockAt:)` returns `nil` before `prepare`. Only editing the block or reloading recovers it.
- **Fix:** report process and load failures separately, retry once on a fresh page, and clear the flag after a successful render.

### E6 — Tall pictures, including phone screenshots, are blurry
**Medium · Agent trace** (the hunter checked the decode sizes with ImageIO) · `MarkdownEditor/Embeds/Media/ImageCache.swift:24, 108`

> **Fixed.** Pictures are decoded at shown width times backing scale, capped at 2.56 million pixels and 16,384 on a side, and decoded again when shown wider. A tall picture can now take up to 10.2 MB.

- **Trigger:** a 1170×2532 screenshot, or a 1000×8000 page capture.
- **What happens:** decoding caps the long side at 1,600 px while the figure is fitted by width. A 1000×8000 image decodes at 200×1600 and is stretched back to the column width.
- **Fix:** cap by displayed width, with a separate limit on total pixels.

### E7 — A symlinked picture goes stale, and a broken one never recovers
**Medium · Agent trace** · `MarkdownEditor/Embeds/Media/ImageCache+FileVersion.swift:15-23`

> **Fixed.** `FileVersion` comes from `stat`, so it describes what a link leads to.

- **Trigger:** `![](link.png)` where `link.png` is a symlink; replace or create its target.
- **What happens:** `FileVersion` is built from the link's own size and date, not the target's, so a changed target looks unchanged. The old picture is stretched into the new frame, and a missing-file notice never retries.
- **Fix:** build `FileVersion` from `url.resolvingSymlinksInPath()`.

### E8 — A playing video stops when the look or page layout changes
**Medium · Agent trace, rated likely** · `MarkdownEditor/Embeds/EmbedAttachment.swift:78`, `Media/PosterView.swift:98-102`

> **Fixed.** The same pane gets the playing view back, restyled, and a player stops only after 250 ms out of the window. Entering or leaving editing still stops it.

- **Trigger:** play a video, then let macOS switch light and dark, change the text size, or resize past the width where pictures gain an outset.
- **What happens:** each invalidates the whole document. `viewProvider` builds a new view on every request, the old one leaves its window and stops itself. Playback returns to the poster and loses its position.
- **Fix:** have the attachment keep and hand back its playing view while the same pane shows it.

### E9 — An error partway through a YouTube video opens the browser without a click
**Medium · Agent trace** · `MarkdownEditor/Embeds/Media/YouTubePlayer.swift:68-75, 96, 127-129`

> **Fixed.** The browser opens only if the video never reached YouTube's playing state. Not run against the real player.

- **Trigger:** the web content process dies, or the player reports an error, minutes into playback.
- **What happens:** `onFailure` stays armed after "ready", so a late failure takes the failed-start path: stop, then open the page in the browser.
- **Fix:** after "ready", a failure should only restore the poster.

### E10 — A narrow table column collapses to one character per line beside wide ones
**Medium · Agent trace** (from the arithmetic) · `MarkdownEditor/Embeds/Table/TableLayout.swift:69-74`

> **Fixed.** Gaps are taken off first and the widest columns give way to a common level, none below the width of its longest word.

- **Trigger:** a five-column table on a 700 pt page where four columns hold long URLs and one holds `12`.
- **What happens:** when the table is too wide, every column is scaled equally, fixed gap included. The narrow column ends up with about 5 pt of text width, so `12` wraps one character per line.
- **Fix:** take the gaps off first, then shrink only the widest columns.

### E11 — Editing a diagram in the split view blanks it and queues outdated renders
**Medium · Agent trace** · `MarkdownEditor/Embeds/EmbedStore.swift:192`, `Diagram/DiagramRenderer.swift:66-75`

> **Fixed.** An edited diagram shows the old drawing until its own is ready, and a queued render nobody waits for is skipped.

- **Trigger:** in a document over 75,000 lines, type inside a large Mermaid block with the preview showing it.
- **What happens:** each batch changes the block's source, so a new attachment starts with no diagram and the preview drops to a blank placeholder. Each version queues a render and none is cancelled, so the final one waits behind the stale ones.
- **Fix:** pass the previous diagram to the replacement attachment, and skip queued renders nobody is waiting for.

### E12 — `http://` videos cannot load in the shipped app
**Medium · Code read** for the missing key; the blocked load is rated likely · `Support/Info.plist`, `MarkdownEditor/Embeds/EmbedContext.swift:7`, `Media/VideoAttachment.swift:33`

> **Fixed.** An unreachable remote video, or a failure on play, shows a notice on the poster and play tries again. `Info.plist` has `NSAllowsArbitraryLoadsForMedia`, which only takes effect in the bundled app and is untested.

- **Trigger:** `![](http://host/clip.mp4)`
- **What happens:** `EmbedContext` accepts `http` and the plist has no `NSAppTransportSecurity` entry, so App Transport Security should block the load in the bundled app. The video is never marked missing, leaving a black box with a play button that plays nothing.
- **Fix:** add `NSAllowsArbitraryLoadsForMedia`, or show `http` video as unavailable.

### E13 — OpenEXR and floating-point TIFF pictures always show "Could not load"
**Low · Agent trace** · `MarkdownEditor/Embeds/Media/ImageCache.swift:118-134`

- **What happens:** the decoded image keeps an extended-range colour space in which an 8-bit bitmap context cannot be made, so the surface is `nil`.
- **Fix:** fall back to sRGB or Display P3 when the context cannot be made.

### E14 — Extremely thin pictures take no height
**Low · Agent trace** · `MarkdownEditor/Embeds/Figure/FigureAttachment.swift:118`

- **Trigger:** a 4000×1 image used as a divider.
- **What happens:** the fitted height of about 0.18 pt rounds to 0.
- **Fix:** use at least 1 pt.

### E15 — Gantt charts come out with tiny text
**Low · Agent trace, rated likely** · `MarkdownEditor/Embeds/Diagram/MermaidPage.swift:17`

- **What happens:** Mermaid's Gantt code takes its width from the hidden 1,600 pt page, and the result is shrunk to the document's width.
- **Fix:** set `gantt.useWidth` in `MermaidConfiguration` to about the page width.

---

## Document lifecycle (`MarkLeaf/Document`, `MarkLeaf/App`)

### D1 — A stale "given-up edits" flag can discard new edits unasked, then block every later open
**High, but rare · Code read** · `MarkLeaf/Document/DocumentSession.swift:106, 153-155, 160-161, 184-189`; the loop is `:70-82` with `:118, 173-176`

> **Fixed.** `hasUnsavedChanges` and `showsGivenUpEdits` became one `changes` value (`none`, `unsaved`, `givenUp`). Typing turns given-up edits back into ordinary unsaved ones, so a failed open keeps the document, and "dirty with no file" can no longer be expressed. Closing and replacing share one path that keeps the document if it was typed into meanwhile.

- **Trigger:**
  1. With Settings open, edit a file on a slow volume, close the main window and choose Don't Save.
  2. Reopen the window and type before the reload finishes, then answer Cancel to the prompt.
  3. Later, open a file that cannot be read (a UTF-16 one, for example).
- **What happens:** only a successful load or `closeDocument` clears `showsGivenUpEdits`. The failed open then calls `closeDocument()`, which drops the new edits with no prompt and leaves `hasUnsavedChanges` true with no file. On the next open, `settleUnsavedChanges` returns `.discard` because there is no file, the `guard !hasUnsavedChanges` check fails and requests the same URL again, and the `while let url = requestedURL` loop re-reads it forever. No file can be opened until the app restarts.
- **Fix:** clear the flag on any new edit or save, never call `closeDocument` while dirty, and reset `hasUnsavedChanges` in `closeDocument`.

### D2 — ⌘S just after "Don't Save" can write the discarded edits
**Medium · Agent trace** (the window is milliseconds locally, longer on slow volumes) · `MarkLeaf/Document/DocumentSession.swift:105-110, 201-203`

> **Fixed,** with D1: saving is refused while only given-up edits are on screen.

- **Trigger:** with Settings open, close the edited document's window, choose Don't Save, and press ⌘S before the reload's read completes.
- **What happens:** `file` is still set and `isReplacing` is not yet true, and `write()` never checks `showsGivenUpEdits`. The discarded text is written, then the earlier read puts the old text on screen, so screen and disk disagree while the document shows as clean.
- **Fix:** refuse `save()` while `showsGivenUpEdits` is set.

### D3 — ⌘S on an unedited document can overwrite newer content with the old copy
**Medium · Code read** · `MarkLeaf/Document/DocumentSession.swift:201-224`, `MarkLeaf/App/FileCommands.swift:17-19`

> **Fixed.** `save()` does nothing without unsaved changes and the menu item is disabled then.

- **Trigger:** open a file, change it in another app, press ⌘S in MarkLeaf without editing.
- **What happens:** Save is disabled only when there is no file, and `write()` never checks `hasUnsavedChanges`. The prompt offers "Save Anyway", which replaces the newer file with the stale copy. When the file has not changed on disk, ⌘S still rewrites it and changes its modification date.
- **Fix:** make Save do nothing when there are no unsaved changes.

### D4 — Saving strips a UTF-8 byte order mark
**Medium · Agent trace** (the hunter confirmed that `String(data:encoding:.utf8)` drops the mark) · `MarkLeaf/Document/DocumentFile.swift:20, 50, 91`

> **Fixed.** `DocumentFile` remembers the mark, keeps it out of the text and writes it back.

- **Trigger:** open a UTF-8 file with a byte order mark and press ⌘S. With D3, no edit is needed.
- **Fix:** remember whether the mark was there and write it back.

### D5 — Opening a file while the main window is closed shows nothing
**Medium · Agent trace** · `MarkLeaf/App/FileCommands.swift:23-28`, `MarkLeaf/App/AppDelegate.swift:21-24`

> **Fixed.** `session.open` brings up the main window before and after the read. Not verified in the running app: the test checks a hook, not a real window.

- **Trigger:** open Settings, close the main window, then ⌘O a file.
- **What happens:** both open paths only call `session.open`; the one `openWindow` call in the app is in `SettingsView`. The document loads unseen, and a read error is invisible too because its alert belongs to the closed window.
- **Fix:** have every user-initiated open bring up the main window.

### D6 — A file opened from Finder while a prompt is up is silently dropped
**Medium · Agent trace, rated likely** · `MarkLeaf/Document/DocumentSession.swift:134, 159-161`

> **Fixed.** The finished read waits for the answer and then opens; after a save in the meantime the file is read again.

- **Trigger:** with a save, close or quit prompt up, double-click another file in Finder, then answer the prompt.
- **What happens:** `settleUnsavedChanges` finds `isAsking` set and returns `.cancel`, and the request is forgotten. The refusal is deliberate; the silence is what looks like a fault.
- **Fix:** keep the request and retry it once the prompt is answered.

### D7 — A slow or hung read blocks every later open
**Medium · Agent trace** · `MarkLeaf/Document/DocumentSession.swift:70-82, 149`

> **Fixed.** A newer request stops the wait for the older read and drops its result. The read itself is not cancelled.

- **Trigger:** open a file on a stalled share, then ⌘O a local file.
- **What happens:** the second open only sets `requestedURL`, and the loop does not look at it until the first read returns. The notice says "Opening local.md…" while the app waits on the other file.
- **Fix:** stop waiting for the older read as soon as a newer request arrives.

### D8 — Two smaller faults in opening
**Low · Agent trace** · `MarkLeaf/App/AppDelegate.swift:22`, `MarkLeaf/Document/DocumentSession.swift:146-181`

- Opening several files at once opens the first and ignores the rest without saying so.
- Re-opening the file already shown reloads it, which resets scroll position, edit mode and undo history.

**Deliberate, but worth knowing:** a file renamed or deleted while open is recreated at its old path on save (`DocumentFile.swift:37`); a writable file in an unwritable folder cannot be saved and there is no Save As (`:65`); saving breaks hard links.

---

## App interface (`MarkLeaf/Designs`, `Outline`, `Window`)

### A1 — Collapsed outline sections carry over into the next document
**Medium · Code read** · `MarkLeaf/Designs/Native/OutlineList.swift:34, 59-64`, `MarkLeaf/Outline/OutlineRows.swift:43-46`

> **Fixed.** The outline expands everything when another file is opened, and keeps collapsed sections across an edit, a save and a reload of the same file.

- **Trigger:** in Native, collapse "Usage" in one README, then open another README that also has a "Usage" with subsections.
- **What happens:** `collapsed` is a set of title paths that nothing clears, and `show(_:)` applies it to whatever items arrive. The second document opens with "Usage" already collapsed.
- **Fix:** clear `collapsed` when another document loads.

### A3 — At small window heights the Editorial type sheet goes under the toolbar
**Medium · Agent trace, rated likely** · `MarkLeaf/Designs/Editorial/TypeSheet.swift:19-50`

> **Fixed.** The header stays and the cards and fields below it scroll when they do not fit.

- **Trigger:** in Editorial, shrink the window to its minimum (480 × 360) and open Typography.
- **What happens:** below 860 pt wide the sheet is about 416 pt tall, bottom-aligned, with no height limit or scrolling. Its header, with the appearance picker and Close, overflows the top by about 56 pt.
- **Fix:** cap the sheet to the available height and let its body scroll.

### A2 — Same-titled sibling sections collapse together
**Low · Code read** · `MarkLeaf/Outline/OutlineRows.swift:43-46`

> **Fixed.** The section path numbers siblings that share a title. A same-titled sibling inserted above a collapsed one takes over its collapse.

- **Trigger:** two `## Example` headings under one parent, each with subsections. Click one chevron.
- **What happens:** both rows have the same path string, so both collapse.
- **Fix:** add an ordinal among same-titled siblings to the path.

### A4 — Gallery and Almanac cards preview a lighter heading than the document gets
**Low · Agent trace** · `MarkLeaf/Designs/Editorial/FontPairing.swift:10, 34-35`, `MarkLeaf/Designs/Editorial/PairingCard.swift:17`

- **What happens:** the card draws with `headingWeight` (regular by default), while the theme sets any sans heading face in semibold.
- **Fix:** derive the card's weight from the same rule as the theme.

### A5 — Clicking empty space below the outline clears the current-section highlight
**Low · Agent trace, rated likely** · `MarkLeaf/Designs/Native/OutlineList.swift:41-57, 128-132`

- **What happens:** the table allows an empty selection, and the delegate ignores row -1, so the highlight is gone until the current section next changes.
- **Fix:** restore the marked row when the selection becomes empty.

### A6 — The hover contents panel can reappear open with no pointer on it
**Low · Agent trace, rated unsure** · `MarkLeaf/Designs/Editorial/Contents/MarginContents.swift:15, 23-41`

- **Trigger:** hover the ticks so the list opens, widen the margin past 164 pt with ⌘-, move the pointer away, then narrow it again.
- **What happens:** `isOpen` is reset only by the narrow branch's hover exit. If SwiftUI sends no exit when that branch is removed, the panel returns open.
- **Fix:** reset `isOpen` when the margin leaves the ticks range.

### A7 — Keyboard focus is lost when the design changes while the find bar has it
**Low · Agent trace, rated likely** · `MarkLeaf/Window/DocumentHost.swift:36-38, 46-51`

- **What happens:** the saved first responder is the window's shared field editor, which is detached from its field when the view moves between layouts.
- **Fix:** when the responder is a field editor, save the control it is editing.

---

## Not settled by reading

These need one run in the app each.

- **Cold launch from Finder.** The comment at `MarkLeaf/App/MarkLeafApp.swift:16-18` says a launch that opens a document skips the event at which SwiftUI shows the window. Quit the app and run `open -a MarkLeaf file.md` to see whether a window appears.
- **Input methods.** A background correction or an embed change can redraw during marked text (`MarkdownPane.swift:252-259` has no `hasMarkedText` check). Type with a Japanese or Chinese input method in live mode in a large document.
- **A playing video scrolled far away.** `LineReleaser` may tear down its view once it is more than five view heights off.
- **Very large tables.** `TableLayout` measures every cell on the main thread and `TableView` draws every row regardless of the dirty rectangle. Profile a 5,000-row table while resizing.
- **Page Down in Editorial** may leave the first unseen line under the top fade.
- **The split divider** on a document over 75,000 lines may re-estimate the whole text at each step of a drag.
- **Settings ▸ Change…** sets `showsTypeControls` before focusing the main window; the Native popover may not appear, especially with the main window closed.
- **`WindowCloseGuard` in full screen**, and whether SwiftUI's own sidebar collapse during a live resize is saved as the reader's choice.

## Checked and found sound

Recorded so that the next review can skip them.

- **Parser:** 64 KiB batch boundaries (split characters, CR/LF across a batch), definitions that come later than their use, U+2028/2029/0085 handling, the `quoteLevels` trap.
- **Incremental reparse:** the splice itself, including CR/LF splits and joins, edits that add or remove definitions, a correction arriving after more typing, outline ids under random edits, highlighter trails after edits, `LineHeights` at line merges.
- **Pane:** two `load`s in a row, `load` during a mode switch, edits reaching `onChange` (none missed, no false ones), no editing possible in `.read`, undo across panes, modes and files.
- **Scrolling:** no negative ranges in `LineReleaser`, no NaN or division by zero at narrow widths, `keptPlace` always cleared, empty documents.
- **Highlighter:** termination of every loop, bounds, order independence of checkpoints, cost of long lines and long blocks.
- **Embeds:** image header parsing on malformed files, `HeldPicture` hold and release balance, YouTube address checks (hosts matched exactly), remote images never fetched, Mermaid continuation handling, `inFlight` cleanup, path traversal in `WebAssets`, the document cannot override `securityLevel`.
- **Lifecycle:** quit always answers at once, ⌘W goes through the close guard, the stored hash is updated after a save, loading does not mark the document dirty, the safe write leaves the original intact on failure.
- **Shipping:** the resource bundle is where the code looks for it in the 0.1.1 disk image, the signature is valid, `release.sh` handles a dirty tree, an existing tag and a failed push, and publishing waits for the check.
