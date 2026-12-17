---
name: product-design
description: >-
  Design a user interface so that a person sees what matters first. Use when
  building, changing or reviewing anything a person looks at, such as an app
  screen, a web page, a component or an email.
---

# Product design

This skill holds reminders for designing what a person looks at and uses.
Each section names what an AI does by default and gives questions to consider
instead.

## Emphasis

Emphasis is whatever draws the eye to an element first, such as a saturated
color, a solid fill, bold or large type, an icon, or the first position in a
view. An element stands out only against plainer neighbours, so each emphasis
added to a view weakens the others in it.

By default an AI styles each element on its own merits, so a label is bold,
a state has a color, a success has a green check, and a failure is red. Each
choice can be defended alone. Together they leave a view in which everything
claims the eye, so the person can't tell what matters and learns to ignore
the marks. This section is biased toward plain elements. When unsure, leave
an element plain.

Consider these questions for each view:

- What did the person open the view for? That element gets the most emphasis
  and comes first. What they use only sometimes is muted, and what they
  rarely use can wait behind a hover or on a detail page.
- Would most items carry this mark? A mark on most rows of a list tells the
  person nothing, so mark the exception and not the common state. For example,
  an agent makes many tool calls and nearly all of them succeed, so a finished
  call needs no green check.
- Does the state ask anything of the person? Red and amber are for something
  that has stopped, or will be lost, unless they act. A warning that shows
  routinely teaches the person to ignore warnings.
- Does the color already mean something? A color has one meaning across a
  product, so reuse a color or use grey before adding a hue.
- How does the rendered view look? Emphasis depends on an element's
  neighbours, so judge a screenshot with realistic data, such as a full list,
  and not the component's code.
