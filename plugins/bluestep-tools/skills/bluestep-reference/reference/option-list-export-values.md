---
description: "Reading option-list items' export values: what get_option_list returns per item (value is missing when the item has none; at most itemLimit items), the GraphQL block for a grouped list (a GROUPED list nests the real items one level down, [{},{}] means groups, not empty items), and sortOrder being global across groups"
---

# Reading option-list export values

> This page holds only what the BlueStep Docs do not have yet: what `get_option_list` answers, the full GraphQL block for a grouped list, and `sortOrder` across groups. That GraphQL reads export values with `relateListOptions` (ask for `value` inside a fragment on the item's own type, an item with no export value reads `value: null`, and its paging arguments return every item) is in the BlueStep Docs, Agent user manual → "GraphQL". Where this page and the Docs disagree, the Docs win.

## Start with `get_option_list`

Start with the gateway's `get_option_list`: per item it returns `value` (the export value; the key
is missing when the item has none), `optionStatus`, `cssClass`, `cssStyle` and `sortOrder`, and for
the list `grouped` and `groups` (seen again 2026-12-09 on a test list). A missing `value` key means
only that the item has no export value.

It returns at most `itemLimit` items (default 50, max 200, from the tool's own schema), so pass
`itemLimit` on a longer list. On a grouped test list the items came back flat, with no key that says
which group an item is in.

## The GraphQL read, for a grouped list

Run it from a signed-in tab (the call is in the Docs page above; the plugin's rules for it are in
[gql-in-a-tab.md](gql-in-a-tab.md)):

```graphql
{
  relateListOptions(id: "<listId>", itemCount: 200) {
    listOptions {
      items {
        __typename
        ... on RelateListGroup {
          topId displayName
          items {
            __typename
            ... on RelateListItem { topId displayName value sortOrder }
          }
        }
        ... on RelateListItem { topId displayName value sortOrder }
      }
    }
  }
}
```

**The list may be GROUPED.** `items` then returns `RelateListGroup` nodes with the real items
nested one level down. A query without the group fragment returns empty objects — `[{},{}]`
means "two groups the query can't see into", **not** "two items with no data".

## `sortOrder` is global across groups

`sortOrder` does **not** match within-group display order, so "render in `sortOrder`" is usually
wrong on a grouped list (no date on this one; not re-run here).
