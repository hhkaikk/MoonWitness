# 用公开 OpenAPI 规范复跑 Playground

这三项检查来自 Resend 已合并的 PR。每项结论适用于表中单个操作的 `application/json` 载荷。检查请求时比较旧版接受的载荷能否通过新版校验，检查响应时比较新版允许的载荷能否通过旧版校验。原始规范为 OpenAPI 3.1 JSON，按 MIT 许可证发布。 [Resend 的许可证](https://github.com/resend/resend-openapi/blob/52ced564cb6dd04c1783294da6da7e60d3ad5e50/LICENSE)

| PR | Playground 检查项 | 预期与实测 | 原始规范 |
| --- | --- | --- | --- |
| [Resend #152](https://github.com/resend/resend-openapi/pull/152) | `GET /emails/receiving/{email_id}` 的 200 响应 | 兼容（`compatible`，退出码 0） | [resend-152-before.json](https://raw.githubusercontent.com/resend/resend-openapi/8c6f120b3b8a72b749d68c0153a69cf0ca9f5cce/resend.json) · [resend-152-after.json](https://raw.githubusercontent.com/resend/resend-openapi/c1b5da2f73a3ef8c81ea54c1a717da44dd1e27e1/resend.json) |
| [Resend #154](https://github.com/resend/resend-openapi/pull/154) | `GET /automations/{automation_id}/runs/{run_id}` 的 200 响应 | 不兼容（`incompatible`，退出码 1） | [resend-154-before.json](https://raw.githubusercontent.com/resend/resend-openapi/90a7e8ecf9ae1572c095b22ffa05aa459a71c2f5/resend.json) · [resend-154-after.json](https://raw.githubusercontent.com/resend/resend-openapi/52ced564cb6dd04c1783294da6da7e60d3ad5e50/resend.json) |
| [Resend #141](https://github.com/resend/resend-openapi/pull/141) | `PATCH /inboxes/{inbox_id}/drafts/{draft_id}` 的请求体 | 无法判定（`unknown`，退出码 2） | [resend-141-before.json](https://raw.githubusercontent.com/resend/resend-openapi/69ea63623463bdb1ea15fa7667bc958065de4a69/resend.json) · [resend-141-after.json](https://raw.githubusercontent.com/resend/resend-openapi/0b2a456ec468f07eb2e6fac73f0a76fb5463823c/resend.json) |

- **兼容。** #152 在 `GetReceivedEmailResponse.properties.headers` 中增加 `"additionalProperties": {"type": "string"}`。两版均允许对象和 `null`，旧版对象允许任意 JSON 值作为邮件头的值。因此，新版允许的响应仍能通过旧版校验。上游说明实际返回的邮件头值此前已是字符串。新版 JSON 来自包含这次修改的自动生成提交。 [#152 合并提交](https://github.com/resend/resend-openapi/commit/b762fefba49273a0fb42f7ffb7cad147f730bc59) · [生成 JSON 的 #150](https://github.com/resend/resend-openapi/pull/150)
- **不兼容。** #154 给 `AutomationRun.properties.status` 的枚举增加 `quota_exceeded` 和 `skipped`。MoonWitness 给出的反例是 `{"status":"quota_exceeded"}`，旧版在 `/status` 处触发 `enum` 校验失败。上游 PR 说明生产服务此前已返回 `quota_exceeded`。两份 JSON 分别取自合并提交的直接父版本与合并结果。 [#154 合并提交](https://github.com/resend/resend-openapi/commit/52ced564cb6dd04c1783294da6da7e60d3ad5e50)
- **无法判定。** #141 给 `InboxDraftAttachmentInput` 添加字符串 `path`，必填项由 `content`、`filename`、`content_type` 改为只有 `filename`。该操作的顶层请求 Schema `UpdateInboxDraftOptions` 在两版中都用 `anyOf` 分支表达至少提交一个字段，并在同层声明 `properties`。求解器在解析旧版请求的这个组合时返回 `source: unsupported schema keyword or value: properties`。新版 JSON 的生成提交也纳入了另一个 PR 对附件 URL 示例的更新。 [#141 合并提交](https://github.com/resend/resend-openapi/commit/b28b80f588c871c78f36d23f6f167c6a85e8eb48) · [URL 示例 #143](https://github.com/resend/resend-openapi/pull/143) · [生成 JSON 的 #142](https://github.com/resend/resend-openapi/pull/142)

## 复跑

下载每行的两份文件，在 Playground 中按顺序载入旧版和新版规范，选择对应方法、路径以及请求体或 200 响应。命令行复跑时，将文件按表中的链接名保存到仓库根目录，然后运行相应命令。

```sh
moon run cmd/cli -- response resend-152-before.json resend-152-after.json "/emails/receiving/{email_id}" get 200
moon run cmd/cli -- response resend-154-before.json resend-154-after.json "/automations/{automation_id}/runs/{run_id}" get 200
moon run cmd/cli -- request resend-141-before.json resend-141-after.json "/inboxes/{inbox_id}/drafts/{draft_id}" patch
```

如需独立验证 #154 的反例，从仓库根目录运行以下 Python 代码。安装 `jsonschema==4.26.0` 后，项目的校验辅助函数会从两份原始规范读取响应 Schema，按 JSON Schema 2020-12 校验反例。

```python
import sys
from pathlib import Path

sys.path.insert(0, "tools")
from verify_public_examples import payload_validator, registry

uri = "urn:moonwitness:resend-pr154"
check = {
    "path": "/automations/{automation_id}/runs/{run_id}",
    "method": "get",
    "kind": "response",
    "status": "200",
}
witness = {"status": "quota_exceeded"}
new = payload_validator(uri, registry(uri, Path("resend-154-after.json")), check)
old = payload_validator(uri, registry(uri, Path("resend-154-before.json")), check)
new.validate(witness)
assert any(
    error.validator == "enum" and list(error.absolute_path) == ["status"]
    for error in old.iter_errors(witness)
)
```
