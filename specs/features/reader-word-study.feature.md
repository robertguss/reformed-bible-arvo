# Reader and word study

A reader opens any chapter or verse by URL, reads it in a chosen translation, selects verses, and studies the Greek or Hebrew behind them without leaving the page.

## Sub-features

- `reader-open`: every chapter and verse URL is a full page with the text in the HTML, the selected verse highlighted and scrolled into view.
- `reader-select`: click or Enter selects a verse, shift-click extends a range; the URL is replaced so the selection is shareable.
- `reader-navigate`: previous and next chapter, a book and chapter picker, and a reference box that resolves typed passages.
- `reader-preferences`: translation and text size are remembered on the device; the translation also shows in the URL as `?t=`.
- `word-study`: the words panel shows the original-language words of the selection; a word opens its lexicon entry and a paged concordance at `?w=<code>`.

## How to get to it (user POV)

- Visit `/` for Romans 1, or any `/<book>/<chapter>` or `/<book>/<chapter>/<verses>` URL such as `/romans/8/28-30`.
- Click a verse, or focus its number and press Enter. Hold Shift and click another verse for a range.
- Click a Greek or Hebrew word in the study column (below the text on a phone).

## Scenarios

```gherkin
Feature: Reader and word study

  @smoke @browser @mobile @aria @screenshot
  Scenario: A verse URL opens with the verse highlighted and its words shown
    When I visit "/romans/8/28"
    Then the Inertia component is "Chapter"
    And verse 28 is highlighted
    And the page title starts with "Romans 8:28"
    And the words panel shows "θεὸν"

  @smoke @browser @mobile
  Scenario: Selecting verses updates the URL and the words panel
    Given I am on "/romans/8/28"
    When I click verse 30
    Then the URL is "/romans/8/30"
    And the words panel shows "προώρισεν"
    When I press Enter on the verse 31 number
    Then the URL is "/romans/8/31"
    When I shift-click verse 28
    Then the URL is "/romans/8/28-31"
    And 4 verses are highlighted

  @smoke @browser @mobile @aria @screenshot
  Scenario: A word opens its lexicon entry and concordance at a shareable URL
    Given I am on "/romans/8/28-31"
    When I click the word "προώρισεν"
    Then the URL contains "w=G4309"
    And the word sheet shows a definition and the occurrence count
    When I reload the page
    Then the word sheet is still open
    When I follow the first occurrence
    Then that verse is highlighted and the word sheet is closed

  @browser @mobile
  Scenario: The translation choice is kept in the URL and on the device
    Given I am on "/romans/8/28"
    When I choose the translation "KJV"
    Then the URL contains "t=kjv"
    And the text reads "all things work together for good"
    When I open the next chapter
    Then the URL is "/romans/9?t=kjv"
    When I visit "/john/3/16"
    Then the URL is "/john/3/16?t=kjv"

  @browser @mobile @aria @screenshot
  Scenario: The picker and the reference box reach any passage
    Given I am on "/john/3/16"
    When I open the picker, choose "Psalms" and chapter 23
    Then the heading is "Psalm 23"
    When I type "gen 1:1" in the reference box
    Then the URL is "/genesis/1/1"
    And the words panel shows Hebrew right to left

  @browser @mobile
  Scenario: A passage that does not exist offers the nearest real one
    When I type "romans 17" in the reference box
    Then I am told it is not a passage in the Bible
    And I am offered "Open Romans 16"

  @smoke @browser @mobile @aria @screenshot
  Scenario: An unknown passage URL answers 404 with a way back
    When I visit "/romans/99"
    Then the response status is 404
    And the Inertia component is "NotFound"
    And the page links to "Open Romans 1"

  @smoke
  Scenario: Selecting a verse is a partial reload
    When I request "/romans/8/29" as an Inertia partial reload of "from_verse,to_verse,highlight,study"
    Then the response has exactly those four props

  @smoke
  Scenario: A stale build is told to reload
    When I request "/romans/8/28" with an older asset version
    Then the response is 409 with "X-Inertia-Location"
```

## Gotchas

- The server sends the chapter text inside `#app` for crawlers and no-JS readers; React replaces it with `createRoot`, so server and client markup must share CSS classes rather than match node for node.
- Shift-click selects text in a browser by default. The reader clears that text selection so the range click still counts.
- Page routes are exempt from rate limiting; the concordance and the reference box call `/v1` and are not.
- The words panel is capped at 30 verses per selection.
