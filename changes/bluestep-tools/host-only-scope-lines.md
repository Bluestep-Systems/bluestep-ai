---
level: patch
section: Changed
---
- **The GraphQL reference says it is the agent's own tooling, never a pattern for a BlueStep One
  component.** `reference/gql-in-a-tab.md`, its line in the `bluestep-reference` index and
  `/b6p-propagate`'s write step now say so; a component reaches data only through its host. The
  page's recipe for building and publishing a component over GraphQL is replaced by a pointer to
  `b6p component build | status | publish`. The change log's reference adds that a component's
  `git push` or `b6p component build | publish` is not logged.
