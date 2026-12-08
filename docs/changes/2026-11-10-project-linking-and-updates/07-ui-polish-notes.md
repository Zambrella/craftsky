# Full-screen project update picker

**New post → Project update** opens the same full-screen sheet as the composer in Flutter and on web. The themed search stays directly below the app bar while results scroll underneath. Each make uses the shared compact saved-post summary for its latest update. Choosing a result opens the composer with the current project details prefilled.

The picker requests the existing post projection from AppView with `includePost=true`. Inline project suggestions keep their original payload.

Picker results show the project title, caption, media and date without the profile header. The web search icon has its own space before the placeholder. Web results use simple dividers and cap the height of image and video previews so a tall image leaves room for the rest of the list.

Selecting a project keeps the picker open and shows the branded spinner beside that project's title. Search and other results wait for the selected project's details. Closing stays available, and a failed load keeps the picker open for retry.

Project update continues the selected make on both clients. To start a separate make, choose Project post from New post.

Both composers use a plain **Project name** label. Members can publish with the field blank.

Link project uses the same borderless icon treatment as the other composer toolbar actions and sits immediately before Schedule in both clients.

Inline project suggestions share the mention and hashtag overlay on both clients. Project rows use a thumbnail or Notebook icon and show the project status when available.

The web composer places linked-project chips below the character count. The chips use the Flutter chip treatment with a paper fill, ink border, semibold text and a plain close icon.

In published post cards, the Notebook icon and named project label share a single link to the selected update.

Project details show the three closest newer posts above the full update and the three closest older posts below it. Both clients use compact dated rows and distinguish project updates from linked posts with different timeline markers. Each side loads a further three at a time, and prepending newer posts preserves the viewed position. The update already shown in details stays out of the timeline rows, and eligible regular posts linking to it still appear.

## Timeline layout

| Request | Result |
|---|---|
| Remove the section headings | Both clients retain accessible group names and show direction on the load controls. |
| Use the usual cutout card | The main post uses the same border, corners and shadow as other post detail cards. |
| Remove the current-update label | The filled marker and full-size post identify the update in view. |
| Give the content more room | The rail sits 16 pixels from the leading edge. The card and compact rows start 32 pixels from that edge, giving them 16 pixels more width. |
| Align the web markers and clear the card edge | The markers are centered on the rail. The active ring fits in its 13-pixel diameter, leaving 9 pixels between it and the card. |
| Remove the Previous update and Latest update buttons | Both clients open other updates through the timeline rows and its existing paging controls. |
| Show status and post text in timeline rows | Project updates show Project update followed by a Finished or WIP badge when available, with a one-line caption below. Linked posts show Linked post above up to two lines of text. Both retain their publication date. |

## Verification

- The Flutter widget test verifies the composer route, search and result placement with phone safe-area insets, shared summary rendering, and continued access to the result and Close button when the keyboard opens. Focused chooser, saved-post and inline suggestion tests also passed.
- On the iPhone simulator against local AppView, the New post menu opened the sheet with a project caption and image. Searching and selecting the project opened the composer with its craft, title and status prefilled.
- Web type checking and production build passed. The authenticated Playwright tests covered the mobile sheet, scrolling with fixed search, selection with the keyboard, and prefilled details.
- AppView race tests against local PostgreSQL covered the optional post projection, visibility, cursor compatibility and the original suggestion payload.
- The open iPhone simulator and web preview both showed the picker without profile details after hot reload and refresh. The added checks cover the authorless summary, search icon spacing, and portrait preview height. All 24 web project and saved-post browser tests passed.
- Held-request tests verified the selected row's spinner and retry in both clients. Flutter verified cancellation on close. Web verified successful prefill after a retry, and all 25 project and saved-post browser tests passed.
- Project timeline verification used a populated local project on the iPhone simulator and mobile web. Flutter widget and authenticated web browser tests covered directional paging, scroll preservation and exact links. Web browser tests also covered restoring both expanded groups with Back. AppView tests exercised directional cursor boundaries and visibility against local PostgreSQL.
- The timeline polish checks cover accessible group names, phone-width spacing and pagination. Authenticated browser tests at 390 and 1100 pixels also compare the current update's border and shadow with an ordinary post card. Guest browsing tests cover desktop, tablet and mobile layouts.
