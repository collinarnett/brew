---
name: research
description:
  "Research a topic: start from a broad question, evaluate what comes back, and
  narrow with more specific searches until there is enough to act on. Use
  whenever the user says to research something, look into a topic, find best
  practices, see what others do, check upstream, or do more or deeper research.
  This includes mid-task requests such as 'research this before you build it'."
---

# Research

Research answers a question you do not yet know the answer to. Do not run a
search that only confirms what you assumed going in. That happens when a query
names the expected answer, when a framework is picked before looking, or when
the search hunts for examples that match the criteria instead of surveying what
exists.

## Method

Search like a funnel: start with a broad question, read what comes back, and let
it decide the next, narrower question.

1. State the goal. Write down what the research has to let you do, such as
   choose a tool or fix a fault. The goal decides when you have enough.

2. Start with the broadest neutral question. Phrase the first searches as open
   questions about the problem itself. "How do people structure configuration
   for a fleet of NixOS machines?" is open. "colmena vs deploy-rs" has already
   chosen the candidates. Do not put a framework, library, product or format
   name into a query unless the user named it or a previous result surfaced it.

3. Evaluate before narrowing. After each round, sort what came back:
   - What do the sources agree on, and is that agreement evidence or repeated
     opinion?
   - Where do they disagree, and why?
   - What is primary (specifications, upstream source, maintainers' issue
     threads, studies) and what is secondary (blogs, vendor posts, listicles)?
   - How old is it? A dated article can describe a tool that has since changed.
     Check the current docs or source before relying on it.

4. Narrow with the next question. Each new search follows from a gap or
   disagreement found in the last round. Keep going until the goal from step 1
   can be met. A handful of searches is rarely enough. Expect many rounds, and
   run independent searches in parallel.

5. Collect the population, then filter. When the question is "what exists"
   (configs, libraries, hooks, prior art), gather everything a neutral query
   returns first, catalogue it without judging relevance, and only then filter
   against the user's criteria. Searching for items that already match the
   criteria hides everything else. The better option is often one nobody thought
   to ask for. Code search across all of GitHub (`language:`, `path:`,
   `filename:` qualifiers) is a good first pass for prior art.

6. Go to the source. Open and read the full page behind each search result. For
   software, read upstream source, changelogs and the issue tracker. For a claim
   with a number, find where the number came from. Say so when a widely repeated
   figure has no primary source.

7. Separate what searching cannot answer. Some questions depend on facts only
   the user has, such as who the audience is or what constraint the result must
   meet. Name those plainly instead of guessing, and keep searching on
   everything else.

## Delegating the reading

When the population is large, split the reading across agents. Give each agent a
neutral brief: the files or queries, what to record, and an instruction not to
judge relevance or filter by any theme. Do the filtering yourself afterwards
against the whole catalogue. An agent that knows your hypothesis looks for
evidence that supports it. Keep the hypothesis out of the brief.

## Reporting

- Lead with the answer to the goal.
- Show how the search narrowed: the questions asked in order and what each one
  settled.
- Mark where the evidence is thin, where sources conflict, and which claims are
  opinion.
- List what could not be read and why (paywall, 403, private repository).
- Name any question only the user can answer.
- End with the sources as markdown links.

Follow the writing rules in CLAUDE.md and `prose-review` for the report itself.
