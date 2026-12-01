# Search, jump and reading comfort

A reader gets anywhere from the keyboard, searches Scripture, the confessions and the commentaries, and reads in the conditions that suit them: dark colours, nothing but the text, a verse copied with its citation. The same library can be handed to an AI assistant.

## Sub-features

- `command-palette`: Ctrl/Cmd+K, or the **Search** button, opens a palette that jumps to a passage or a confession article without a round trip and searches Scripture in the reader's translation as they type.
- `search-page`: `/search?q=<words>&in=<scripture|confessions|commentary>` lists results per area with the matched words marked, pages by cursor, and says so when nothing matches or the search cannot be completed.
- `display-options`: the **Aa** dialog holds text size, colours (device, light, dark) and focus mode; all are remembered on the device.
- `copy-with-citation`: **Copy** beside the selected passage puts the verses and their citation on the clipboard.
- `study-with-ai`: the **AI** dialog gives the MCP address and a client configuration to copy.
- `content-security-policy`: every response allows only this origin's scripts, styles, fonts, images and requests.

## How to get to it (user POV)

- Press Ctrl+K (⌘K on a Mac) on any page and type `ps 23:4`, `wsc 1`, `heidelberg`, or the opening words of a verse.
- Press Enter on the last palette row, or open `/search?q=only+comfort`, to search every area.
- On a chapter page, press **Aa** for display options, **AI** for assistant setup, and **Copy** beside the passage name in the study column.

## Scenarios

```gherkin
Feature: Search, jump and reading comfort

  @smoke @browser @mobile
  Scenario: The palette jumps to a passage and to a confession article
    Given I am on "/romans/8/28"
    When I open the palette, type "ps 23:4" and press Enter
    Then the URL is "/psalms/23/4" and verse 4 is highlighted
    When I open the palette, type "wsc 1" and press Enter
    Then the URL is "/confessions/wsc/1"

  @browser @mobile @aria @screenshot
  Scenario: The palette finds a verse from its opening words
    When I open the palette and type "the lord is my sheph"
    Then "Psalm 23:1" is offered
    When I choose it
    Then the URL is "/psalms/23/1"

  @smoke @browser @mobile @aria @screenshot
  Scenario: The search page searches Scripture, the confessions and the commentaries
    When I search for "only comfort" from the palette
    Then the URL is "/search?q=only+comfort" and "2 Corinthians 7:7" is listed
    When I choose "Commentary" and press "Show more"
    Then more results appear
    When I choose "Confessions"
    Then "HC Q1" is listed with "comfort" marked
    When I follow "HC Q1"
    Then the URL is "/confessions/hc/1"

  @browser @mobile
  Scenario: A search that finds nothing says so
    When I visit "/search?q=zzyzx"
    Then I am told nothing in Scripture has all of those words, and that words are matched whole

  @smoke
  Scenario: The search page is not indexed and escapes the query
    When I request "/search?q=%22%3Eonly+comfort"
    Then the page is marked noindex
    And the query appears escaped in the search box

  @smoke
  Scenario: A prefix search matches the unfinished last word
    When I request "/v1/search?q=god+predest&prefix=true&scope=translation:bsb"
    Then I receive verses containing "predestined"

  @browser @mobile
  Scenario: The selected verses copy with their citation
    Given I am on "/romans/8/28"
    When I press "Copy" beside the passage
    Then the clipboard holds the verse in quotation marks followed by "(Romans 8:28, BSB)"

  @browser @mobile @aria @screenshot
  Scenario: The AI dialog gives the MCP address and a client configuration
    When I press "AI"
    Then the dialog shows this site's "/mcp" address
    When I press "Copy configuration"
    Then the clipboard holds a JSON entry naming that address

  @browser @mobile @aria @screenshot
  Scenario: Dark colours can be chosen and are remembered
    When I open Display and choose "Dark"
    And I reload the page
    Then the page background is dark

  @browser @mobile @aria @screenshot
  Scenario: Focus mode leaves only the text and the way to the next chapter
    When I open Display and choose to read without the header and study column
    Then neither is visible
    When I follow "Romans 9 ›"
    Then I am still in focus mode
    When I press Escape
    Then the header is back

  @smoke
  Scenario: Every page carries the content security policy
    When I request "/romans/8/28"
    Then the "Content-Security-Policy" header starts with "default-src 'none'; script-src 'self';"
```

## Gotchas

- Search matches whole words. "work" does not find "works"; only the last word can be a prefix, and only when `prefix=true`.
- The palette and the Scripture tab search one translation (`scope=translation:<id>`), which the index answers directly. The Confessions and Commentary tabs use `kind=`. An unscoped search, or `kind=commentary`, over several very common words can run out of the server's per-request work budget and answer 500; the page shows "could not be completed" with a retry.
- Results are fetched from `/v1/search` by the browser, so they count against the per-IP rate limit and a failed search never fails the page.
- The policy forbids inline styles and scripts. Inertia's progress bar is told not to inject its stylesheet (`progress: { includeCSS: false }`); its bar is styled in `index.css`. React's `style` prop is applied through the CSSOM, which the policy allows.
- Colours are defined once with `light-dark()`; `data-theme` on `<html>` only switches `color-scheme`. A saved choice is applied when the script loads, so a reader whose choice differs from their device sees the device's colours for an instant on a full page load.
- The favicon is not content-hashed but is served with the other immutable assets, so a new design needs a new file name (`favicon-v1.svg`).
