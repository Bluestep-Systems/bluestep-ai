# Code Patterns

> This page holds only what the BlueStep Docs do not have yet: the merge report patterns (server to browser bridge, `B.net.pageContent()` placements, per-row data) and the client-side dialog pattern. Query patterns are in the BlueStep Docs, BlueStep.js (BSJS) → Forms and queries, "Read a query and its records"; endpoint request, response and routing are in the BlueStep Docs, REST (script). Where this page and the Docs disagree, the Docs win.

## Contents

- [Merge Report Patterns](#merge-report-patterns)
- [Error Handling Patterns](#error-handling-patterns)

## Merge Report Patterns

Server code (`scripts/app.ts`) can access `B`; client code (`static/script.ts`, built to `static/.build/script.js`) runs in the browser and cannot. Bridge the two with `window` variables.

### Server-side setup

```typescript
// scripts/app.ts - renders the page container
const dashboardId = 'dashboard_123';
const isSuper = B.optUser.map(u => u.isGlobalSuper()).orElse(false);

const vars = `
  <script>
    window.dashboardId = '${dashboardId}';
    window.isSuper = ${isSuper};
    window.endpointUrl = '/b/apiEndpoint';
  </script>
`;
B.net.pageContent('vars').HEADER_SCRIPTS_BOTTOM().addContent(vars).insert();

B.out = '<div id="app-container">Loading...</div>';
```

### `B.net.pageContent()` placements

`B.net.pageContent(lookup)` injects content into a specific location of the page. Chain one placement method, then `.addContent(html)`, then `.insert()`.

- `.HEADER_SCRIPTS_BOTTOM()` — bottom of the scripts section in `<head>` (most common for variables)
- `.HEADER_SCRIPTS_TOP()` — top of the scripts section in `<head>`
- `.HEADER_CSS_BOTTOM()` / `.HEADER_CSS_TOP()` — CSS section in `<head>`
- `.HEADER_TOP()` / `.HEADER_BOTTOM()` — top/bottom of `<head>`
- `.PAGE_END()` — near the bottom of the page (default)

### Passing per-row data (queue / lazy-init pattern)

When a merge-report column renders per-row data, use a queue + lazy-init pattern rather than a `window` global. It was written for a timing race where `DOMContentLoaded` fires before the inline `<script>` from `B.out` has executed. On a report's own page a run did not show that race: a `window` value set from `B.out` was there from `DOMContentLoaded` on (BlueStep Docs, BlueStep.js (BSJS) → Merge reports, "The static bundle"). With **Asynchronous Loading** the `B.out` text arrives after `load` ("Load a merge report after the page"). The per-row case below is as reported, not re-run.

```typescript
// scripts/app.ts - push the value and trigger init if ready
const clientId = name.fields.clientCode.val();
B.out = `<script>
  (window._myPending = window._myPending || []).push("${clientId}");
  if (window._myInit) window._myInit();
</script>`;

// static/script.ts - define _myInit and self-call at load time (no DOMContentLoaded)
function initWidget(clientId: string): void {
  const root = document.getElementById('my-root') as HTMLElement | null;
  if (!root) return;
  // ... render using clientId
}

(window as any)._myInit = function(): void {
  const pending: string[] = (window as any)._myPending || [];
  (window as any)._myPending = [];
  while (pending.length) initWidget(pending.shift()!);
};

(window as any)._myInit(); // drain anything queued before this script loaded
```

Use a **unique namespace per report** (e.g. `_myReportPending`) so multiple reports on the same page don't collide.

### Client-side initialization

```typescript
// static/script.ts - main application logic
(async function() {
  const dashboardId = window.dashboardId;
  const endpointUrl = window.endpointUrl;
  try {
    const response = await fetch(endpointUrl, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ action: 'loadDashboard', dashboardId })
    });
    const data = await response.json();
    if (data.success) initializeApp(data.config);
    else console.error('Failed to load:', data.error);
  } catch (error) {
    console.error('Error initializing:', error);
  }
})();
```

## Error Handling Patterns

### Try-catch with user feedback (client-side)

SweetAlert2 v8.18.4 API (`type:`, `result.value`) — not v11. See [common-gotchas](../gotchas/common-gotchas.md#sweetalert2-version-differences).

```typescript
async function performAction() {
  try {
    const result = await apiCall();
    if (result.success) {
      Swal.fire({ type: 'success', title: 'Success', text: 'Operation completed successfully' });
    } else {
      throw new Error(result.error || 'Operation failed');
    }
  } catch (error) {
    console.error('Error performing action:', error);
    Swal.fire({ type: 'error', title: 'Error', text: error.message || 'An error occurred' });
  }
}
```
