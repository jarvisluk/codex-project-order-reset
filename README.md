# Codex Project Order Reset

## Prompt

```text
Fix the macOS ChatGPT/Codex sidebar bug where “By project → Last updated” is selected but project groups remain locked in a persisted order.

Use this repository to safely remove only the top-level project-order key from ~/.codex/.codex-global-state.json. Before changing anything, inspect the local state without exposing project paths and obtain explicit approval. Fully quit ChatGPT/Codex, preserve a timestamped backup, perform a validated atomic JSON update, restart the app, and confirm that project-order remains absent. Do not terminate Codex Proxy, alter other settings, leave launchd jobs or helper processes behind, or publish external comments without prior review. Stop without changing the original file if the state is invalid, a dependency is unavailable, or the app cannot fully quit.
```

## Problem

The macOS ChatGPT/Codex desktop app can keep project groups in the persisted `project-order` even when **By project → Last updated** is selected. Recent activity may reorder conversations inside a project without moving the project group itself. The field can reappear after a local or SSH project is created or synchronized, causing the sidebar to become locked again.

This behavior is tracked in [openai/codex#31836](https://github.com/openai/codex/issues/31836) and [openai/codex#33077](https://github.com/openai/codex/issues/33077).

## Repository capabilities

The included [`reset-codex-project-order.sh`](reset-codex-project-order.sh) provides a repeatable macOS workaround that:

- gracefully quits ChatGPT/Codex and waits for its app-server to stop;
- validates the Codex global state before modifying it;
- creates a timestamped backup of the complete state file;
- atomically removes only the top-level `project-order` key;
- verifies the resulting JSON and restarts ChatGPT/Codex;
- fails without replacing the original state when validation or shutdown fails;
- creates no launchd job, persistent helper, or background loop.

The script targets `/Applications/ChatGPT.app`, uses `~/.codex/.codex-global-state.json`, requires macOS and `jq`, and is intended as a temporary workaround rather than an official fix. Pinned-project behavior and all unrelated Codex settings remain outside its scope.

## License

[MIT](LICENSE)
