# Codex Project Order Reset

一个针对 macOS ChatGPT/Codex 桌面应用的临时修复工具。它会清除左侧项目列表中持久化的 `project-order`，用于处理已经选择 **By project → Last updated**，但项目分组仍被固定顺序锁定的问题。

> 这是 workaround，不是官方修复。应用在新增或同步本地/SSH 项目后可能重新生成 `project-order`，届时需要再次运行脚本。

## 适用范围

- macOS 上的 ChatGPT/Codex 桌面应用
- 应用位于 `/Applications/ChatGPT.app`
- 状态文件位于 `~/.codex/.codex-global-state.json`
- 菜单已经选中 **By project → Last updated**，但项目本身没有按最近活动排序

脚本不会修改任务数据库、项目目录、SSH 配置或其他 Codex 设置；它只从全局状态 JSON 中删除 `project-order`。

## 使用方法

先安装 `jq`：

```bash
brew install jq
```

然后在 macOS 的独立「终端」中运行：

```bash
./reset-codex-project-order.sh
```

不要从 Codex 内嵌终端运行，因为脚本会自动退出 ChatGPT/Codex，内嵌终端可能随应用一起终止。

如需延长等待应用退出的时间：

```bash
CODEX_QUIT_TIMEOUT_SECONDS=60 ./reset-codex-project-order.sh
```

## 脚本会做什么

1. 检查 `jq`、应用目录和状态文件。
2. 验证状态文件是有效 JSON。
3. 请求 ChatGPT/Codex 正常退出，并等待主程序和 app-server 停止。
4. 创建带时间戳的完整备份：

   ```text
   ~/.codex/.codex-global-state.json.before-project-order-reset-YYYYMMDD-HHMMSS
   ```

5. 通过临时文件原子地删除 `project-order`，并再次验证 JSON。
6. 重新启动 ChatGPT/Codex。

如果应用未能在超时时间内完全退出，脚本会停止，不会修改状态文件。脚本不会创建 launchd 任务或常驻后台进程。

## 恢复备份

如果需要恢复，先完全退出 ChatGPT/Codex，然后将选定的备份复制回去：

```bash
cp -p \
  ~/.codex/.codex-global-state.json.before-project-order-reset-YYYYMMDD-HHMMSS \
  ~/.codex/.codex-global-state.json
open /Applications/ChatGPT.app
```

请将示例中的时间戳替换为真实备份文件名。

## 给 Codex 的处理 Prompt

如果不想直接运行脚本，可以把下面这段 Prompt 交给 Codex，让它先检查现场再处理：

```text
请处理这台 Mac 上 ChatGPT/Codex 左侧项目列表被持久化顺序锁定的问题。

目标：清除 ~/.codex/.codex-global-state.json 中的 project-order，让“By project → Last updated”重新按最近活动排列项目。

请严格按以下流程执行：

1. 先只读检查状态文件是否存在、JSON 是否有效，以及 project-order 当前是否存在、包含多少项。不要输出项目路径或其他可能敏感的状态内容。
2. 检查 /Applications/ChatGPT.app、bundle id 和当前 ChatGPT/Codex 主进程；不要结束 Codex Proxy 或其他无关进程。
3. 在删除任何字段前，明确告诉我影响，并等待我明确同意。
4. 获得同意后，让 ChatGPT/Codex 正常退出，并等待主进程及其 app-server 完全停止。不要在应用仍运行时直接修改状态文件，也不要默认使用 SIGKILL。
5. 为完整状态文件创建带时间戳的备份。
6. 使用 jq 和同目录临时文件，只删除顶层 project-order；验证新文件仍是有效 JSON，并确认 project-order 已不存在后再原子替换原文件。不要修改其他键。
7. 重新启动 /Applications/ChatGPT.app。
8. 启动后再次验证 project-order 仍不存在，并确认没有遗留 launchd 任务、临时脚本或后台循环。
9. 最后报告备份路径、验证结果和任何失败点。若 jq 缺失、应用无法完全退出、状态文件无效或校验失败，立即停止并保留原文件。

不要公开发表 GitHub 评论、Issue 或其他外部内容；如认为需要补充公开信息，先给我草稿审核。
```

## 已知问题

- `project-order` 可能在创建或同步新项目，特别是 SSH 项目后再次出现。
- 该问题已有公开报告：[openai/codex#31836](https://github.com/openai/codex/issues/31836) 和 [openai/codex#33077](https://github.com/openai/codex/issues/33077)。
- 该工具只解除持久化项目顺序；置顶项目仍会按照应用本身的置顶逻辑显示。

## 风险说明

这个工具会修改 Codex 的本地全局状态文件。虽然脚本会在修改前创建完整备份，但仍建议关闭其他可能同时操作该状态文件的工具。不要把备份文件提交到 Git，因为其中可能包含本地项目路径或其他私人状态。

## License

[MIT](LICENSE)
