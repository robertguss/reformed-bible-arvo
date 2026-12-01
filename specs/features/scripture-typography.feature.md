# Scripture typography

The reader sets the text the way its publisher prints it: prose in paragraphs, poetry in indented lines, and psalm titles apart from the psalm. Verse numbers stay in the text, and a verse is still selected with one click.

## Sub-features

- `paragraphs`: prose verses run on inside a paragraph; a new paragraph starts where the translation starts one, even in the middle of a verse.
- `poetry`: each line of a psalm or a prophet's oracle is its own line, with second lines indented further and a gap where the source leaves a blank line.
- `psalm-titles`: a title such as "A Psalm of David" is set in italics above the first line.
- `whole-verse-selection`: clicking any line of a verse selects the whole verse, and every line of it is highlighted.

## How to get to it (user POV)

- Open any chapter, such as `/romans/8` for prose or `/psalms/3` for poetry.
- Side-by-side comparison keeps one row per verse, because rows have to line up across translations.

## Scenarios

```gherkin
Feature: Scripture typography

  @smoke @browser @mobile @aria @screenshot
  Scenario: A psalm is set as a title and indented lines
    When I visit "/psalms/3/1"
    Then "A Psalm of David" is set as a title above the first line
    And the second line of a couplet starts further in than the first
    And verse 1 is highlighted on all three of its lines

  @browser @mobile
  Scenario: Prose runs on in paragraphs and any line of a verse selects it
    When I visit "/romans/8"
    Then the first paragraph holds more than one verse
    When I visit "/psalms/3" and click the second line of verse 1
    Then the URL is "/psalms/3/1"
    And verse 1 is highlighted

  @smoke @browser @mobile
  Scenario: The page the server sends is laid out as the reader lays it out
    When I load "/psalms/3/1" without JavaScript and again with it
    Then both show the same paragraphs, in the same styles, with the same text

  @smoke
  Scenario: A corpus without paragraph data still reads one verse per line
    Given a verse row carries no "blocks"
    Then the reader and the server page put each verse on its own line
```

## Gotchas

- Paragraph data is a list of starts, not a second copy of the text. Each verse row may carry `blocks: [{at, style}]`: a paragraph of USFM style `style` starts at character `at` of that verse's text. The style `b` is a blank line before the block that follows it.
- `at` is a JavaScript string index. The pack step refuses a verse whose text has a character outside the Basic Multilingual Plane, so the same number is also a character index in Mo.
- The layout is written twice: `frontend/src/lib/layout.ts` for the reader and `web/scripture-html.mo` for the server page. The browser suite compares the two on a real psalm; change them together.
- A class named `block` collides with Tailwind's `block` utility, so paragraphs use `para` and `para-<style>`.
- A verse can be several elements now. Only its first carries `id="v<N>"`; count verses with `.verse[id]`, not `.verse`.
- The Berean Standard Bible prints a numbered psalm title inside verse 1, so its title is the first part of that verse. The KJV, ASV and WEB print titles as headings.
- `get_passage` and the other `/v1` capabilities do not return `blocks`. Only page props carry them.
