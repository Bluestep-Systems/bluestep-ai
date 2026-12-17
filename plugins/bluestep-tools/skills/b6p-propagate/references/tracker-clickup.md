# The record on a ClickUp task (read only when `tracker.kind` is `"clickup"` in `.bluestep/project.json`)

The record's text, its state and when it changes are in `record.md`. This page says where they go
on a ClickUp task and how to read and write them. Two custom fields on the task's list hold the
record:

- **"Propagation list"** — a long-text field with the text.
- **"Propagation"** — a dropdown with the state: Not needed / Pending / Partial / Done.

No comments (a task can have many) and no checklists (the ClickUp connector cannot write them).
The list is `tracker.listId` in `.bluestep/project.json`; the field names are `tracker.listField`
and `tracker.statusField`, with the defaults "Propagation list" and "Propagation"
(`project-config.md`).

## Where the text lives

1. **The "Propagation list" field**, when the task's list has a long-text field by that exact
   name. The field keeps the text byte for byte up to at least about 41,000 characters (20 targets
   of 40 lines). ClickUp refuses much longer text with `FIELD_012 "Value is too many characters"`.
   Never cut lines to fit: tell the user and stop.
2. **Fallback: the task description**, when the list has no such field. The same text goes in the
   fenced `propagation-list` block that `record.md` › "The text spot" describes, with the same
   rules: rewrite only the lines inside it, add it at the end when there is none. Use the fence,
   not plain marker lines: ClickUp escapes plain markdown on the way back (`\---`, `\[ \]`), and a
   fence comes back exactly.

When the field exists but is empty and the description has a block (the field was added later),
start from the block's text and write it to the field. Leave the description as it is.

## The "Propagation" dropdown

Its values and when each applies are the state table in `record.md`.

- Set it **by option id**, never by name or position. The connector's `clickup_get_custom_fields`
  returns the options with their ids. The REST task read lists them under the field's
  `type_config.options`.
- Reading it back: the connector returns the option as `{id, name, orderindex}`. The REST task
  read returns only the option's **orderindex**; map it to the name through
  `type_config.options`.
- No "Propagation" field on the list, or no option with that name: skip it silently.
- Set it in the same write as the list, shown in the same preview.
- Close-out answer "not needed": set it to Not needed. No list is written.

## Three routes, in order

None is required. Use the first one that works for this user. Each acts as the user, so the user
needs access to the task's list. A user without access can still use route 3 and hand the text to
someone who has.

### 1. The ClickUp MCP connector

ClickUp's official connector, which the user connects in their agent tool and signs in to with
OAuth (no token). The tool names below are the connector's own; the agent tool may add a prefix.

- **Read:** `clickup_get_task` with `include: ["custom_fields"]` (add `"description"` for the
  fallback). The long text comes back as is, the dropdown as `{id, name, orderindex}`.
- **Field and option ids:** `clickup_get_custom_fields` for the task's list.
- **Write the field and the dropdown:** `clickup_update_task` with
  `custom_fields: [{ id: <field id>, value: <text> }, { id: <dropdown id>, value: <option id> }]`.
- **Write the fallback:** `clickup_update_task` with `markdown_description` (the whole
  description, changed only inside the fence).
- **New task** (close-out, on the user's yes): `clickup_create_task` in the config's list.
- The connector cannot create custom fields; the list admin adds them (below).
- Calls per workspace per day are capped by the ClickUp plan. On `RATE_LIMIT_EXCEEDED`, use the
  next route.

### 2. The REST API, only with the user's own token

Only when the user has set their own ClickUp personal token in `CLICKUP_API_TOKEN`. Never look for
another variable or anyone else's token. Base `https://api.clickup.com`, header
`Authorization: <token>`.

- **Read:** `GET /api/v2/task/{taskId}?include_markdown_description=true`. `custom_fields` holds
  both fields with their `id`, `type`, `value` and, for the dropdown, `type_config.options`.
- **Write a field:** `POST /api/v2/task/{taskId}/field/{fieldId}` with `{"value": "<text>"}`, or
  `{"value": "<option id>"}` for the dropdown.
- **Write the fallback:** `PUT /api/v2/task/{taskId}` with `{"markdown_content": "<whole
  description>"}`.
- **New task:** `POST /api/v2/list/{listId}/task` with `{"name": "<title>"}`.
- **From Windows PowerShell 5.1, send the body as UTF-8 bytes.** A string `-Body` mangles non-ASCII
  characters, which would damage the user's text in the description:

  ```powershell
  Invoke-RestMethod -Method Post -Uri $uri -Headers @{ Authorization = $env:CLICKUP_API_TOKEN } `
    -ContentType 'application/json; charset=utf-8' `
    -Body ([Text.Encoding]::UTF8.GetBytes($json))
  ```

  Node's `fetch` sends UTF-8 as is.

### 3. Paste

With no connector and no token, print the text for the user:

- The whole new "Propagation list" text in one code block, with: "Open the task, replace all the
  text in the Propagation list field with this, and set Propagation to `<value>`."
- For the fallback, the whole fenced block, with: "Replace the `propagation-list` block in the
  description with this."
- To read the record, ask the user to paste the field's text (or the description block).

## Setup text for the list admin

Print this for whoever administers the list. The flow works on a task without the fields too (the
description fallback, no dropdown). No task template or automation is needed: fields on a list
exist on every task in it.

```
Custom fields to add to this list:
- "Propagation list" - type Text area (Long Text). Holds what the change touched
  and which target orgs have it. Written by the agent; do not reformat it.
- "Propagation" - type Dropdown, options in this order:
  Not needed, Pending, Partial, Done
```
