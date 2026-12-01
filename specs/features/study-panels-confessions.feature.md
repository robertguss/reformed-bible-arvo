# Study panels and confessions

Beside the text, a reader sees what the historic Reformed tradition says about the selected verses: commentary, confessions and catechisms, and cross-references. They can lay translations side by side, arrange the study column, and read every confession with its proof texts linking back to Scripture.

## Sub-features

- `commentary-panel`: opens on the first commentator covering the passage, switches between every commentator that covers the chapter at `?c=<id>`, and pages through long passages.
- `confessions-panel`: lists the confession and catechism articles that cite the selected verses, with their text.
- `cross-references-panel`: lists cross-references by vote, previews a target in place, and pages through all of them.
- `compare-translations`: up to three more translations sit beside the first at `?p=<ids>`, joined by verse.
- `workbench-layout`: panels can be removed, added and reordered; the layout and the reading position are remembered on the device, and `/` resumes the last position.
- `confession-pages`: `/confessions`, `/confessions/<id>` and `/confessions/<id>/<article>` are full pages; an article lists its proof texts, and each opens in the reader.

## How to get to it (user POV)

- Open any verse, such as `/romans/8/28`. The study column is beside the text; on a phone it is a dock below the text with one tab per panel.
- Press **Compare** in the header to add translations.
- Follow a citation in the Confessions panel, or the **Confessions** link in the header, to read a confession.

## Scenarios

```gherkin
Feature: Study panels and confessions

  @smoke @browser @mobile @aria @screenshot
  Scenario: Commentary opens on the default commentator, pages, and switches
    When I visit "/romans/8/28-39"
    Then the commentary panel shows "John Calvin" selected
    When I press "Show more"
    Then more sections appear
    When I choose "Matthew Henry"
    Then the URL contains "c=matthew-henry"
    And the commentary panel shows Matthew Henry on the passage

  @smoke @browser @mobile
  Scenario: Confessions citing the verse are listed with their text
    Given I am on "/romans/8/28"
    Then the confessions panel links to "HC Q1" and "WCF 5.7"
    And it shows "What is thy only comfort in life and in death?"

  @browser @mobile @aria @screenshot
  Scenario: Cross-references preview in place and page through all of them
    Given I am on "/romans/8/28"
    When I press "Preview" on the first cross-reference
    Then its verse text appears under it
    When I press "Show more"
    Then all 43 cross-references are listed

  @browser @mobile @aria @screenshot
  Scenario: A second translation sits beside the first and follows to the next chapter
    Given I am on "/romans/8/28"
    When I open Compare and tick "KJV"
    Then the URL contains "p=kjv"
    And each verse shows both translations
    When I open the next chapter
    Then the URL still contains "p=kjv"

  @browser @mobile
  Scenario: The layout and the reading position are remembered
    Given I am on "/romans/8/28"
    When I remove the "Cross-references" panel and move "Confessions" up
    And I reload the page
    Then the panels are in the order I left them
    When I visit "/psalms/23/4" and then "/"
    Then the URL is "/psalms/23/4"

  @mobile @aria @screenshot
  Scenario: On a phone the study column is a dock showing one panel at a time
    Given I am on "/romans/8/28" at phone width
    When I press the "Confessions" tab
    Then only the confessions panel is visible

  @smoke @browser @mobile @aria @screenshot
  Scenario: A confession article lists its proof texts and each opens in the reader
    Given I am on "/romans/8/28"
    When I follow "HC Q1" in the confessions panel
    Then the URL is "/confessions/hc/1"
    And the Inertia component is "ConfessionArticle"
    And the page shows the answer and its Scripture proofs
    When I follow the proof "Romans 8:28"
    Then verse 28 of Romans 8 is highlighted

  @browser @mobile @aria @screenshot
  Scenario: The confessions index leads to an outline and from article to article
    When I visit "/confessions" and follow "The Westminster Shorter Catechism"
    Then the outline lists "What is the chief end of man?"
    When I follow "WSC Q1" and then "WSC Q2 ›"
    Then the URL is "/confessions/wsc/2"
    When I follow "Bible"
    Then I am back at my last reading position

  @smoke
  Scenario: An unknown confession or article answers 404
    When I visit "/confessions/nope" or "/confessions/hc/999"
    Then the response status is 404
    And the Inertia component is "NotFound"

  @smoke
  Scenario: Switching commentator reloads only the commentary
    When I request "/romans/8/28?c=matthew-henry" as an Inertia partial reload of "commentary"
    Then the response has exactly that one prop

  @smoke
  Scenario: A page's cursor continues on the API
    Given the "cross_references" prop of "/romans/8/28" carries a cursor
    When I request "/v1/cross-references/Romans 8:28" with that cursor
    Then I receive the remaining cross-references
```

## Gotchas

- Everything a verse selection changes arrives as page props read straight from the corpus, in one partial reload. Only what the reader opens afterwards ("Show more", a preview, "Show all") calls `/v1`, which is rate-limited per IP.
- Cursors in page props are made for the `/v1` capability of the same name, so the first "Show more" continues where the props stopped.
- Proof texts are listed under an article in the order the edition gives them. The data does not anchor each proof to a phrase of the article.
- A class named `outline` collides with Tailwind's `outline` utility and draws a border; the article lists use `toc`.
- `/` resumes the saved position only on a full page load. Links back to the reader from confession pages read the saved position themselves.
- Visually hidden labels are absolutely positioned. The text and study panes are `position: relative` so those labels scroll with their pane; without it they stretch the document and the whole page scrolls as one.
