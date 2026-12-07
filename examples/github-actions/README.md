# 在 GitHub Actions 中检查 OpenAPI 兼容性

1. 将已有的 OpenAPI 3.1 JSON 规范提交到目标分支的 `openapi/openapi.json`。
2. 将 [示例检查清单](moonwitness-checks.json) 放到 `openapi/moonwitness-checks.json`，按需填写你的路径、请求方法和响应状态键。
3. 将 [示例工作流](openapi-compatibility.yml) 复制到 `.github/workflows/openapi-compatibility.yml`。如果换用其他文件路径，同步修改工作流中的 `OPENAPI_PATH`、`CHECKS_PATH` 和 `pull_request.paths`。

在 MoonWitness 仓库中可用 `moon run cmd/cli -- discover old.json new.json` 生成候选清单，再选出要由 CI 保护的请求和响应。

工作流从 PR 的 `base.sha` 读取旧规范，从 GitHub 生成的测试合并提交读取新规范和检查清单。它使用只读仓库权限、带版本的 MoonWitness 和固定版本的 MoonBit。有意调整检查清单时，请和 API 变更一起审查。 [GitHub 的 `pull_request` 事件说明](https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows#pull_request)

`MOONWITNESS_REVISION` 默认使用 `refs/tags/v0.3.0`。也可以把它替换为 MoonWitness 仓库中可下载的 40 位提交 SHA，该提交需要包含批量 CLI 和 `tools/github_actions_summary.mjs`。试用模式还依赖 v0.3.0 的 `batch` 报告和 `discover` 清单格式。

打开 Actions 运行页的 **Summary** 可查看三类判定的计数。摘要列出前 25 项不兼容或无法判定的检查，显示方法、路径、请求或响应状态键，以及可用的 JSON Pointer、关键字、缺失属性或无法判定的原因。根位置显示 `根（空 JSON Pointer）`，较长字段会截断。 [GitHub Actions 运行摘要说明](https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-commands#adding-a-job-summary)

从一次运行的 **Artifacts** 下载 `moonwitness-report`，其中的 `moonwitness-report.json` 保留判定、反例和无法判定的原因。文件默认保留 7 天。

工作流默认使用严格模式 `strict`。将工作流中 `jobs.compatibility.env` 下的 `MOONWITNESS_MODE` 改为 `trial`，即可在试用期间把需要复核的载荷留在 Actions 告警、运行摘要和 JSON 报告里。

| 批量检查结果 | 严格模式 | 试用模式 |
| --- | --- | --- |
| 全部兼容 | 通过 | 通过 |
| 至少一项不兼容 | 失败，保留反例 | 失败，保留反例 |
| 报告完整且清单可核对，部分或全部载荷无法判定 | 失败，保留原因 | 通过并告警，需人工复核 |
| 配置、输入、清单或报告有误 | 失败 | 失败 |

试用模式放行 `unknown` 前，会核对报告与清单逐项对应，并用 `discover` 确认两份规范均可解析，且清单中的每个选择器都能在两份规范中找到 `application/json` Schema。已选载荷内部的 `unknown` 交给人工复核，包括尚未支持的 Schema 关键字和求解预算到限等情况。完整的 OpenAPI 和 JSON Schema 标准校验可由同一 CI 中的规范校验步骤执行。

如果把 `OpenAPI 兼容性` 设为合并必需的状态检查，删除 `pull_request.paths` 筛选，让每个 PR 都产生检查结果。GitHub 会将因路径筛选而跳过的必需检查留在待处理状态。 [GitHub 的路径筛选说明](https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-syntax#onpushpull_requestpull_request_targetpathspaths-ignore)

在 MoonWitness 仓库根目录可以先用订单样例试跑同一个清单。命令返回 `1`，报告中的反例是 `{"quantity":51}`。

```sh
moon run cmd/cli -- batch examples/orders-old.json examples/orders-new.json examples/github-actions/moonwitness-checks.json
```

## 复跑 Resend 的真实 PR

Resend 的 PR #154 在自动化运行的响应规范中补齐了 `quota_exceeded` 和 `skipped` 状态。用合并提交的直接父版本和合并结果做比较，可以复现旧版响应枚举拒绝 `quota_exceeded` 的情况。上游在 PR 中说明，生产服务此前已经会返回 `quota_exceeded`。 [上游 PR](https://github.com/resend/resend-openapi/pull/154) · [合并前规范](https://raw.githubusercontent.com/resend/resend-openapi/90a7e8ecf9ae1572c095b22ffa05aa459a71c2f5/resend.json) · [合并后规范](https://raw.githubusercontent.com/resend/resend-openapi/52ced564cb6dd04c1783294da6da7e60d3ad5e50/resend.json) · [MIT 许可证](https://github.com/resend/resend-openapi/blob/52ced564cb6dd04c1783294da6da7e60d3ad5e50/LICENSE)

将两份上游规范分别保存为 `resend-before.json` 和 `resend-after.json`，用下面的清单只检查该操作的 HTTP 200 响应。 [Resend 检查清单](resend-pr154-checks.json)

```sh
moon run cmd/cli -- batch resend-before.json resend-after.json examples/github-actions/resend-pr154-checks.json
```

这项检查返回 `incompatible` 和退出码 `1`。反例为 `{"status":"quota_exceeded"}`，失败位置是 `/status`，规则是 `enum`。已用独立的 JSON Schema 校验器确认该响应通过合并后规范，会被合并前规范拒绝。严格模式和试用模式都会让这次检查失败并保留反例。
