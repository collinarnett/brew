# Prose Review

Review the specified file (or the most recently written prose) for the habits that mark text as machine-written, and fix them without changing what the text says. The catalog of habits, with sources, is `writing-tells.md` in this skill's directory. It is the only list of habits. This file describes how to run the review.

## Before reviewing

1. Settle the format. A format the user asked for wins over every style rule. A checklist stays a checklist and slides stay points and claims with no dialogue. Never merge requested bullets into paragraphs.
2. Identify the audience and register. Name who reads the text and what they will do with it. A customer presentation, a report for managers and a developer how-to need different vocabulary and different amounts of technical detail. Ask when the audience is unclear.
3. Match the voice. When the text goes out under the user's name (merge request descriptions or issue comments), read several of the user's own recent examples of the same kind of text and imitate them. Otherwise follow the existing voice of the document.

## Running the review

4. Hand the review to an independent reviewer, a subagent that did not write the draft. Brief it with the file path and the catalog path, and have it read every sentence against the whole catalog, including list items, headings, captions and frontmatter. A word search cannot find most habits in the catalog, because they are sentence structures.
5. The reviewer reports each finding as the exact sentence, the catalog entry it matches and a suggested rewrite. It does not edit the file.
6. Apply the fixes. Compare each rewrite with the original sentence and confirm it keeps the original's facts and who does what.
7. Send the revised file back to the same reviewer. It verifies each earlier finding against the new text and looks for habits the rewrite introduced. Repeat until it reports nothing.

## Docstrings and comments

Review docstrings and comments against the catalog and against the language's own conventions, such as PEP 257 for Python or Haddock markup for Haskell. Read each comment as someone who has only the code would read it.

## Adding to the catalog

When the user flags a habit the catalog does not cover, add it to `writing-tells.md` under the section it fits. Illustrate it with an invented example. Never copy the flagged sentence into the catalog. The catalog is in a public repository, and flagged sentences often name an employer, a product or a person.
