# Writing tells to leave out

Prose of every kind (documentation, slides, comments, commit messages,
changelogs and chat replies) leaves out the habits listed here. They are
the recognizable marks of text written by language models, Claude's in
particular (a habit typical of Claude is called a *claudism*). Most come
from a public catalog, a study, or a count of the habits in Claude-written
text. The sources are at the end. This file is the checklist a draft is
read against.

One instance of a pattern is rarely the problem. Readers notice density: a
contrast frame in every paragraph, three dashes in a sentence, the same
opener on every reply. A pattern marked *(crowd)* comes from crowdsourced
lists and forum threads rather than a study or a primary catalog. A
pattern marked *(review)* was flagged by a reader in review of a draft.

## Habits counted in Claude-written text

Counted over about 230,000 words of Claude's messages in one long coding
session, its 788 commit messages, and the prose it added to the docs,
README, CHANGELOG and plan.

- Sentence fragments as openers, a gerund or "Now the" with no subject:
  "Writing the full graph module now.", "Now the rule itself." (over 250
  times). Write the subject and verb, or leave the sentence out.
- Announcing each next step with "I'll …" (623 times). Do the step.
- The ", not X" contrast (226 times): "unknown, not established". State
  the positive fact.
- A colon before every elaboration (one line in eight ends in one). Use a
  period where the colon groups nothing.
- "Agreed" and "You're right" as the opening word (59 times), then a
  restatement of the reader's point.
- "Shall I go on?" and other near-identical closing questions (27 times).
- "Status:" and "Where things stand" as fixed labels.
- *exactly* as an intensifier (171 times), mostly "exactly the", "exactly
  what", "exactly this".
- *lands* for "merges" or "takes effect" (57 times).
- In written prose, long sentences chained with ", so" (once every 300
  words), and *whose* for things ("a backend whose entry exists").
- Trailing clauses tacked onto a finished sentence: ", with X", ", which
  Y", ", plus Z", ", giving/leaving/making W" ("split here to fit, with
  comments added"). End the sentence, or write the second fact as its own
  sentence.
- Template sentences reused verbatim ("typechecks cleanly under
  `-Wall`").
- Sweeping quantifiers: "Every install creates a generation", "Each
  rebuild adds …". Name the command or thing that does it.

## Words

*delve, dive into, underscore, navigate* (figurative), *realm, landscape*
(figurative), *testament, robust, seamless, intricate, comprehensive,
holistic, transformative, game-changing, groundbreaking, cutting-edge,
harness, pivotal, crucial, vital, foster, vibrant, tapestry, meticulous,
bolstered, garner, enduring, showcasing, highlighting, emphasizing,
multifaceted, leverage, quietly* (as a marker of understated change),
*paradigm, synergy, mature* (as a grade), *real* ("the real problem"),
*really, throughline, seam, clearly, obviously, Additionally, Furthermore,
Moreover*. [WP] [CL] [SP] [KAS] [AHS]

*named* as the verb for choosing or filling in a value: "users who named
a region", "Named a plan: 412", "the teams members named". Say what the
person did with the form or field: *selected*, *chose*, *entered*,
*listed*.

## Stock phrases

"a testament to", "shed light on", "pave the way", "stands as", "serves
as", "marking a significant shift", "reflecting a broader trend", "boasts
a", "in the heart of", "diverse array", "at the end of the day",
"double-click on", "lean into", "north star", "strategic imperative",
"pressure-test", "right-size", "key takeaways", "lessons learned", "we've
seen this movie before", "the first wave of a multi-year transition".
[WP] [CL]

## Metaphors

Mannered prose puts a figure where a plain statement exists: "a dial worth
turning" for "a parameter worth varying", "earns its keep" for "still
matters" [F51]. The engineering family is the most cited: *load-bearing*,
*the engine*, *physics* ("different physics"), *shape* ("the shape of the
problem"), *surfaces* as a verb, *lives* ("the complexity lives in X"),
*holds*, *carries* ("carries the argument"), *moves*, *points*, *rides on*,
*hands you*, *reaches for*, *does the heavy lifting*, *compounds*, *belt
and suspenders* (crowd), *scaffolding*, *plumbing*, *surface area*,
*knobs*, *levers*. [CL] [F51] [PADDO] [ARIZE]

## Intensifiers and sincerity markers

*genuinely* (crowd), *honestly*, "the honest answer", "the honest
version", *frankly*, *actually* (crowd), *truly* (crowd), "the whole
game", "the entire point", "the only thing that matters", "full stop",
"worth stating plainly", "this matters", "deserves a moment", "a fact
worth internalising". [CL] [ARIZE] [PADDO] [NHI]

## Hedges

Stacks of *almost, tends to, largely, roughly, with few exceptions* on a
claim that should be stated or measured [LTC]; "according to available
sources", "if accessible" [WP]; invented observation ("most people I've
talked to", "every team I've worked with") [CL]; "hand-waving".

## Contrast frames

"Not just X, but also Y"; "It's not X, it's Y"; "No X. No Y. Just Z.";
"not a style but an attractor"; litotes for confidence ("not difficult
to specify", "not optional"); "isn't just faster, it's cheaper"; "Not a
detail. A design decision."; "a topology, not a genre"; "Y rather than X"
where nobody proposed X; manufactured counterpoints. [WP] [CL] [LTC]
[EX] [ARIZE] [KAS]

## Openers

"In today's rapidly evolving …", "When it comes to", "At its core", "This
is where X comes in", "Let's break it down", "It's worth noting that",
"It's important to note that", "It cannot be overstated", "Let's
explore", "Now let's turn to", "Moving on to", "Great question",
agreement words as the first word ("Yes", "Exactly", "Correct"),
"Absolutely!", "Certainly!" (crowd), "You're absolutely right" (crowd).
[CL] [F51] [WAPO]

A document or section that opens by describing itself ("This guide
covers how to set up the build and the rules reviewers apply", "This
section lists the conventions") *(review)*. Open on the first thing the
reader needs: the first step, the rule, the fact.

## Closers

"What I'd leave you with", "what I want you to see", a last line that
restates the thesis, the fake-profound kicker ("The future isn't coming.
It's already here."), "That's it. That's the whole thing.", the
aphoristic ender ("evidence of training, not of virtue"), a completion
claim made without checking ("Perfect! It now works.", crowd), an offer
of more work after every reply. [CL] [NAS] [LTC] [F51]

## Transitions and signposts

"Here's where it gets interesting", "Here's the thing", "which brings me
back to", announcing caveats or structure before giving them ("Four
caveats belong at the front"), the suspense hook ("has a name", "the
cleanest organizing idea is this"), "Better posed:", "in other words",
"put differently", restating the question before answering, the colon
reveal ("What nobody tells you: …"), "Here's the part that surprises
people", "falls out of", "follows directly", the corrective pivot ("It
would be wrong, though, to call …"). [CL] [LTC] [NAS] [ARIZE]

## Lists and formatting

Bold-term-colon bullets as the default list; vertical lists of
inline headers after a colon; bold scattered through prose; bullets and
headings for a short answer; lists of three by default (up 35% between
two model versions [ARIZE]); a bullet summary at the end; `---` dividers
in place of headings; title case in headings; skipped heading levels;
headings that hold only other headings; tables where prose would do;
emoji. [WP] [CL] [ARIZE] [AHS]

## Punctuation

Em dashes in density (one model measured at 12.9 per 1,000 words, its
successor at 0.05 [ARIZE]); several dashes in one sentence; spaced-dash
asides; the colon reveal; curly quotes in plain-text files; a semicolon
standing in for *but* ("exists in theory; in practice, …"). [CL] [WP]
[LTC] [ARIZE] [EX]

Semicolons anywhere in prose *(review)*: a list whose items are split by
semicolons ("the parser, which reads input; the cache, which stores
results; and the server"), or two clauses joined by one ("It skips slow
tests; run them with a flag"). Write separate sentences, or a list whose
items need only commas.

## Rhythm

Four or more short declaratives in a row; mirrored-clause symmetry ("the
first wastes X, the second misleads"); uniform sentence length in either
direction; elegant variation, cycling synonyms to avoid repeating a noun
("The agent handles your email. The assistant drafts replies."); dense
paragraphs of long sentences (Opus 5's ran 58% longer than its
predecessor's [PADDO]); sentences that circle a point and then announce
it; the deflating tail clause ("and no more"); several sentences in a row
starting with the same word; repeated trigrams in one document. [CL]
[LTC] [KAS] [WP] [SST]

## Assistant voice

Apologies ("I apologize for any confusion", crowd); "I appreciate your
question" (crowd); flattery; agreement that flips under pushback, and its
overcorrection ("I'm going to have to hold the line"); asking permission
for work already requested ("Shall I …?", "Want me to …?") [F51];
describing the next step instead of doing it ("Next, I'll …") [F51];
promising later work ("let me know when …") [F51]; questioning whether
work is worth doing (crowd); knowledge-cutoff disclaimers; the reflexive
humility line ("this could be wrong"). [WP] [LTC] [BGS]

## Content

Significance inflation ("marks a shift", "sets the stage for", "indelible
mark"); vague attribution ("experts argue", "studies show", "industry
reports"); promotional register ("boasts", "renowned", "commitment to");
vague connection ("associated with"); false ranking ("the one that
surprised me most"); discovery arcs ("I didn't set out to …"); "reopens a
settled question"; overclaiming; ranking one's own claims ("the most
important point"); "is correct, and it can be made precise"; raising the
stakes ("because they shape everything that follows"); "The trap is …";
boilerplate that would fit any project unchanged; balanced prose that
takes no position. [WP] [CL] [LTC] [ARIZE] [KAS]

## Reader and audience

- Sections nobody asked for: next steps, recommendations, a roadmap or
  open questions appended to an answer or a report. *(review)*
- Text that assumes the reader saw the conversation that produced it:
  "as discussed", a change cited only by number ("stacked on #42"), a
  reference to an earlier draft. Give the reader the fact itself.
  *(review)*
- A register that does not fit the reader: chatty phrasing in a formal
  presentation, implementation detail in a summary for managers, terms a
  newcomer cannot know in an introduction. *(review)*
- An inanimate subject doing a person's work: "The page walks a new user
  through setup", "The script takes your build to production". Give the
  action to the person who performs it, or use a verb a page can do:
  "This page shows how to set up …". *(review)*

## Cohesion

- Sentences that do not follow from the one before. Each sentence picks
  up something the previous one introduced. A paragraph that reads as a
  list of unrelated facts needs its sentences linked or reordered.
  *(review)*
- Pronouns with more than one possible antecedent. After "Admins approve
  requests from contractors", the next sentence's "They" could mean
  either group. Repeat the noun. *(review)*

## Code comments and documentation

Comments that restate the line below (`-- increment the counter`);
comments that narrate history or the conversation ("previously", "now
uses", "as requested", "no longer"); task or ticket numbers in comments;
paragraphs of comment over a few trivial lines; doc comments that restate
the signature ("Gets the user by id"); documentation nobody asked for.
[GH] [EX] In code itself: speculative fallback branches, duplicated
helpers, tests that perform diligence without catching a named bug,
catch-all exception handlers, scope beyond the request, whole-file
rewrites for small changes. [AHS] [F51]

## Sources

- [WP] Wikipedia, [Signs of AI writing](https://en.wikipedia.org/wiki/Wikipedia:Signs_of_AI_writing).
- [CL] [claudisms.ai](https://claudisms.ai/) and its
  [JSON list](https://claudisms.ai/claudisms.json), a crowdsourced banlist.
- [LTC] Link and Think, [a catalog of Claude clichés](https://www.linkandth.ink/p/catalog-of-claude-cliches).
- [NHI] [nhimg.org, "claudism"](https://nhimg.org/glossary/claudism/).
- [F51] Anthropic, [prompting Claude Fable 5.1](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/prompting-claude-fable-5-1)
  ("mannered prose").
- [ARIZE] Arize, an evaluation of Opus 5 against Opus 5.5 writing habits.
- [PADDO] paddo.dev, [A dial worth turning](https://paddo.dev/blog/a-dial-worth-turning/).
- [SP] [sam-paech/antislop-sampler](https://github.com/sam-paech/antislop-sampler)
  slop lists; [SS] EQ-Bench slop score; [SST] lemon07r/SlopScoreTool.
- [NAS] petergyang/no-ai-slop; [KAS] kjmagnan1s/anti-slop; [AHS]
  zhuyansen/awesome-humanizer-skills (GitHub).
- [EX] blog posts on "load-bearing" and Claude's tics; [BGS] a write-up
  of Reddit reports (crowd); [GH] anthropics/claude-code issue #65961 on
  comments; [WAPO] Washington Post analysis of ChatGPT messages.
- Kobak et al., [excess vocabulary in PubMed abstracts](https://arxiv.org/html/2406.07016v1).
- Google developer documentation style guide,
  [word list](https://developers.google.com/style/word-list) and
  [headings](https://developers.google.com/style/headings).
