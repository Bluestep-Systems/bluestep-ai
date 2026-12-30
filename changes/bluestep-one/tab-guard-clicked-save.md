---
level: patch
section: Fixed
---
- **The tab guard also stops a script that saves by pressing the page's own button.** It looked only
  for a GraphQL mutation in the script, so a script that clicked *Save* changed data with no card. It
  now also asks when a script opens with a comment that says it saves, submits, signs or deletes, or
  clicks a control named Save, Submit, Sign or Delete. *Show details* on the card shows that script.
  A click made with the browser's `computer` tool is still not seen: Claude asks in chat first.
