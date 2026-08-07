# Codex Project Order Reset

## Prompt

```text
Use https://github.com/jarvisluk/codex-project-order-reset and run ./reset-codex-project-order.sh from that repository to clear the persisted Codex project order. Do not reimplement the cleanup or edit the Codex state manually. The script handles quitting Codex, removing the locked project order, and reopening Codex after the cleanup. When it finishes, confirm that Codex has restarted and report whether the reset succeeded.
```

## Problem

The macOS ChatGPT/Codex desktop app can keep project groups in the persisted `project-order` even when **By project → Last updated** is selected. Recent activity may reorder conversations inside a project without moving the project group itself. The field can reappear after a local or SSH project is created or synchronized, causing the sidebar to become locked again.

This behavior is tracked in [openai/codex#31836](https://github.com/openai/codex/issues/31836) and [openai/codex#33077](https://github.com/openai/codex/issues/33077).

## Repository capabilities

The included [`reset-codex-project-order.sh`](reset-codex-project-order.sh) provides a repeatable macOS workaround that:

- gracefully quits ChatGPT/Codex and waits for the desktop process to stop;
- delegates cleanup to a detached one-shot worker so it survives the Codex app exiting;
- validates the Codex global state before modifying it;
- creates a timestamped backup of the complete state file;
- atomically removes only the top-level `project-order` key;
- verifies the resulting JSON and restarts ChatGPT/Codex;
- fails without replacing the original state when validation or shutdown fails;
- uses an atomic lock to prevent overlapping resets, then removes the lock after success or failure and leaves no persistent helper or background loop.

The script targets `/Applications/ChatGPT.app`, uses `~/.codex/.codex-global-state.json`, requires macOS and `jq`, and is intended as a temporary workaround rather than an official fix. Pinned-project behavior and all unrelated Codex settings remain outside its scope.

## License

[MIT](LICENSE)
