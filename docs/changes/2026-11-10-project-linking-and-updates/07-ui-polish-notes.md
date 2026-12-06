# Full-screen project update picker

**New post → Project update** opens the same full-screen sheet as the composer in Flutter and on web. The themed search stays directly below the app bar while results scroll underneath. Each make uses the shared compact saved-post summary for its latest update. Choosing a result opens the composer with the current project details prefilled.

The picker requests the existing post projection from AppView with `includePost=true`. Inline project suggestions keep their original payload.

Picker results show the project title, caption, media and date without the profile header. The web search icon has its own space before the placeholder. Web results use simple dividers and cap the height of image and video previews so a tall image leaves room for the rest of the list.

Selecting a project keeps the picker open and shows the branded spinner beside that project's title. Search and other results wait for the selected project's details. Closing stays available, and a failed load keeps the picker open for retry.

Project update continues the selected make on both clients. To start a separate make, choose Project post from New post.

Both composers use a plain **Project name** label. Members can publish with the field blank.

Link project uses the same borderless icon treatment as the other composer toolbar actions and sits immediately before Schedule in both clients.

Inline project suggestions share the mention and hashtag overlay on both clients. Project rows use a thumbnail or Notebook icon and show the project status when available.

In published post cards, the Notebook icon and named project label share a single link to the selected update.

Project history lists the other updates and linked posts. The update already shown in details stays out of the paginated results, and eligible regular posts linking to it still appear.

## Verification

- The Flutter widget test verifies the composer route, search and result placement with phone safe-area insets, shared summary rendering, and continued access to the result and Close button when the keyboard opens. Focused chooser, saved-post and inline suggestion tests also passed.
- On the iPhone simulator against local AppView, the New post menu opened the sheet with a project caption and image. Searching and selecting the project opened the composer with its craft, title and status prefilled.
- Web type checking and production build passed. The authenticated Playwright tests covered the mobile sheet, scrolling with fixed search, selection with the keyboard, and prefilled details.
- AppView race tests against local PostgreSQL covered the optional post projection, visibility, cursor compatibility and the original suggestion payload.
- The open iPhone simulator and web preview both showed the picker without profile details after hot reload and refresh. The added checks cover the authorless summary, search icon spacing, and portrait preview height. All 24 web project and saved-post browser tests passed.
- Held-request tests verified the selected row's spinner and retry in both clients. Flutter verified cancellation on close. Web verified successful prefill after a retry, and all 25 project and saved-post browser tests passed.
