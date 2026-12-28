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

Emphasis is whatever makes a person look at an element first, such as a
saturated color, a solid fill, bold or large type, an icon, or the first
position in a view. An element stands out only against plainer elements nearby,
so each emphasis added to a view weakens every other emphasis in the view.

By default an AI picks each element's style without regard to the rest of the
view, so a label is bold, a state has a color, a success has a green check, and
a failure is red. Each choice can be defended alone, but together the choices
emphasize everything in the view. So the person can't tell what matters, and
learns to ignore the marks. This section is biased toward plain elements. When
unsure, leave an element plain.

Consider these questions for each view:

- What did the person open the view for? That element gets the most emphasis
  and comes first, and what they use only sometimes is muted.
- Would most items get this mark? A mark on most rows of a list gives the person
  no information, so mark the exception and not the common state. For example,
  nearly all of an agent's tool calls succeed, so a finished call gets no green
  check.
- Does the state need the person to act? Red and amber are for something that
  has stopped, or will be lost, unless they act. If a warning appears
  routinely, the person learns to ignore warnings.
- Does the color already mean something? A color has one meaning across a
  product, so reuse a color or use grey before adding a hue.
- How does the rendered view look? An element's emphasis depends on the elements
  nearby, so judge a screenshot with realistic data, such as a full list, and
  not the component's code.

## Amount

By default an AI adds a setting for every choice the code allows and a
button for every action. People have to look past all those controls on
every visit. Favor fewer controls and keep useful information visible.

Consider these questions for each view:

- What need have you seen that a good default and the existing controls
  leave unmet? For example, someone may want to keep a wallet linked for
  one-off payments and rule out automatic charges. Without a concrete need
  for a choice, leave the option out.
- When would the person look for the action? For example, show "Retry"
  beside a failed message. If the person needs to know about the failure
  before opening the chat, mark the chat in the list.
- What does the person do most often here? Keep common actions in view.
  Less common actions can go in a menu. Even in Settings, put the options
  people change most often first and tuck rarely changed options deeper
  in the relevant section.
- What does the person come to read or copy? A value they rarely change
  may still be worth showing at a glance.
- What would be unclear without the help text? For example, "49m" could
  mean time elapsed or time left, so show "49m left". Offer extra detail
  in a tooltip on hover or keyboard focus, or behind an info button on
  touchscreens.

## Copy

Copy is the text on a screen, such as labels, buttons, messages and help text.

By default an AI adds text even where the person already knows what to do.
An AI also borrows terms such as "peer", "sync" or "mempool" from the code.
This section is biased toward fewer, plainer words.

Consider these questions for each screen:

- If the person hears the text and control names read aloud in order, can
  they tell what the screen is for and what each control does?
- What would the person lose if you cut these words? For example, in a chat
  the person uses every day, the up arrow at the bottom right of the message
  field already means "Send". Omit the visible label and keep "Send" as the
  button's accessible name.
- Would someone reading quickly, under stress and in their second language
  understand each sentence?
- Is each term the person must learn worth learning? A term they see only once
  is rarely worth learning, so use plain words in place of the term.
- When a button needs a label, does the label name the action? For example,
  "Send 5,000 sats" gives the action and amount. "Confirm" gives neither.

## State

By default an AI builds the happy path, in which every action succeeds. But an
action can also be pending or fail, and a view can be empty. A screen that
doesn't show these states leaves the person unsure whether anything happened.
This section is biased toward showing every state.

Consider these questions for each action the person can take:

- Once they act, can they tell at once whether the action worked, is still in
  progress, or failed? Plain text such as "Sent" is as clear as a green check,
  so save the emphasis for a failure.
- While an action is pending, does the screen show how long the action may
  take, and whether the person can leave?
- Does a failure message include what the person can do next?
- Does each confirmation step prevent a mistake that the person could make here?
  Otherwise the person learns to click through confirmations without reading the
  text, including a confirmation that prevents a real mistake.
- What does the view show a new user, who has no data yet?

---

The Copy and State sections adapt ideas from Mogashni Naidoo's Bitcoin UX
design skill, https://github.com/mouxdesign/VibeDesignSkillBitcoin.
