---
level: patch
section: Changed
---
- **`/b6p-setup` names every `b6p` copy when they differ.** The npm global folder, a Node version manager's folder and a standalone binary can each hold one, and the user's terminal may run a different copy than the agent's shell. The setup still judges the copy its own shell runs (the one the other skills use), and when other copies show a different version it lists each path and version and hands over the update for the copy that is too old.
