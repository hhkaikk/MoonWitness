# 在 GitHub Actions 中检查 OpenAPI 兼容性

1. 将已有的 OpenAPI 3.1 JSON 规范提交到目标分支的 `openapi/openapi.json`。
2. 将 [示例检查清单](moonwitness-checks.json) 放到 `openapi/moonwitness-checks.json`，按需填写你的路径、请求方法和响应状态键。
3. 将 [示例工作流](openapi-compatibility.yml) 复制到 `.github/workflows/openapi-compatibility.yml`。如果换用其他文件路径，同步修改工作流中的 `OPENAPI_PATH`、`CHECKS_PATH` 和 `pull_request.paths`。

工作流从 PR 的 `base.sha` 读取旧规范，从 GitHub 生成的测试合并提交读取新规范和检查清单。它使用只读仓库权限、固定提交的 MoonWitness 和固定版本的 MoonBit。有意调整检查清单时，请和 API 变更一起审查。 [GitHub 的 `pull_request` 事件说明](https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows#pull_request)

示例中的 `MOONWITNESS_REVISION` 指向已公开且支持 `batch` 的提交。要使用组合规则、对象属性数量等较新的求解功能，请在目标版本的代码可下载后，把该变量替换为包含所需功能的 40 位提交 SHA。MoonWitness 检出步骤的 `ref` 会读取这个变量。

从一次运行的 **Artifacts** 下载 `moonwitness-report`，其中的 `moonwitness-report.json` 保留判定、反例和无法判定的原因。文件默认保留 7 天。

| CLI 退出码 | 工作流结果 |
| --- | --- |
| `0` | 清单中的检查全部兼容，任务通过 |
| `1` | 至少一项不兼容，任务失败，报告保留反例 |
| `2` | 无法判定或输入有误，任务失败，报告保留原因 |

如果把 `OpenAPI 兼容性` 设为合并必需的状态检查，删除 `pull_request.paths` 筛选，让每个 PR 都产生检查结果。GitHub 会将因路径筛选而跳过的必需检查留在待处理状态。 [GitHub 的路径筛选说明](https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-syntax#onpushpull_requestpull_request_targetpathspaths-ignore)

在 MoonWitness 仓库根目录可以先用订单样例试跑同一个清单。命令返回 `1`，报告中的反例是 `{"quantity":51}`。

```sh
moon run cmd/cli -- batch examples/orders-old.json examples/orders-new.json examples/github-actions/moonwitness-checks.json
```
