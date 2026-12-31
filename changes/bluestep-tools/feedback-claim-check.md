---
level: minor
section: Changed
---
- **`/bspecs-feedback` checks a draft's claims before asking you to file it.** It looks up "the reference does not say
  X" in the installed reference and the local copy of the BlueStep Docs, and any tool behaviour, id or API given as
  expected in the tool's own description or the Docs. It also searches the repo's public issues once for the same request;
  this needs no GitHub account. The confirm step shows what was checked and what it said, so you can drop or narrow an
  item that is already covered. A claim that cannot be checked is still sent, marked "not checked".
  The search and the send step now also have a Windows PowerShell form, where plain `curl` failed.
