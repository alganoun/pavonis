# Pavonis: the product

Pavonis is a native Mac app to run a day of work with coding agents: start them, see who waits for an answer, read the
tickets they work on, review what they changed, and follow the ones that run in the cloud.

It is a **standalone app built on Herdr Core**, which it ships. It is not a theme or a mod of the Herdr app, and never
needs it.

It is first a personal tool, for one person on one Mac. It can be [shared](../README.md#share-it) as an app.

## What matters most

1. **The agent that waits.** At any moment, the user sees who needs them, and answers in one or two actions.
2. **The real terminal.** An agent runs in a real terminal, never in an imitation. Typing feels immediate, and no key
   reaches the wrong session.
3. **The work goes on.** Programs keep running when Pavonis quits, is updated or crashes.
4. **Nothing is sent by surprise.** Pavonis writes to GitLab, starts a cloud agent or merges only when the user asks.
5. **It says what it knows.** Silence is not waiting, a lost connection is not an end, and no ticket is better than the
   wrong one.

## The design

The [design guide](design/README.md) says how Pavonis looks. A screen is finished when it follows it, in a large window and in
the smallest one. A button without a feature behind it is not shown.

## Not planned

Editing code, a browser, tiled terminals, machines other than this Mac, Windows and Linux.
