---
level: patch
section: Fixed
---
- **A query's categories are read back with `inspector`.** After creating or repairing a query, the
  reference now sends the agent to the `inspector` tool, which lists the query's must-have, must-not-have
  and any-of categories, instead of a GraphQL read. GraphQL stays as the fallback, and is still how the
  unit a query runs in is read.
- **Every `read_log` call needs the `ORG_LOGS` endorsement.** The page on merge report logs no longer
  says it is unsettled for one script's log: `scope: SCRIPT` is refused without it too.
