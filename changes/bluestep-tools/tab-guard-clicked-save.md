---
level: patch
section: Fixed
---
- **The tab guard also asks before a script that saves by pressing the page's own button.** It looked
  only for a GraphQL mutation in the script, so a script that clicked *Save* changed data with no
  question. It now also asks when a script opens with a comment that says it saves, submits, signs or
  deletes, or clicks a control named Save, Submit, Sign or Delete. `reference/gql-in-a-tab.md` says
  what the guard does not see (a click made with the browser's `computer` tool, a control with
  another name), and that a clicked save needs the user's yes in chat first.
