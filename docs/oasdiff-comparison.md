# 与 oasdiff 的对照实验

用 MoonWitness `v0.3.0` 和 oasdiff `v1.42.0` 比较同一对 OpenAPI 3.1 JSON 文件。两边命令均先传基准版，再传修订版。请求比较旧客户端能发出的数据，响应比较新服务端能返回的数据。oasdiff 使用默认规则的 `breaking` 命令，结果按相同路径、方法、状态码和字段核对。 [oasdiff 版本](https://github.com/oasdiff/oasdiff/releases/tag/v1.42.0) · [breaking 命令说明](https://github.com/oasdiff/oasdiff/blob/v1.42.0/docs/BREAKING-CHANGES.md)

## 对照结果

| 场景 | MoonWitness | oasdiff `breaking` |
| --- | --- | --- |
| 订单数量的 `anyOf` 拆分漏掉 51 | 不兼容，反例为 `{"quantity":51}` | 空数组，无破坏性报告 |
| 等价改写，把 1–100 拆为 1–50 和 51–100 | 两个方向均兼容 | 正向为空，反向报出 `request-property-any-of-removed`、`request-property-max-set` 和 `request-property-min-set` |
| SDK 的 200 响应新增 `pending` | 不兼容，反例为 `{"status":"pending"}` | 报出 `response-property-enum-value-added` |
| GitHub PR 列表的 GET 200 响应允许省略 `assignee` | 不兼容，生成一份首项缺少该属性的数组 | 报出 `response-required-property-removed`，定位到 `items/assignee` |
| GitHub 仓库详情的 GET 200 响应 | 不兼容，新版允许的 `template_repository` 对象被旧版 `anyOf` 拒绝 | 该 GET 操作无破坏性报告 |
| GitHub 组织详情的 GET 200 响应 | 不兼容，反例的 `secret_scanning_push_protection_custom_link_enabled` 为 `null` | 该 GET 操作无破坏性报告 |

等价改写前后，`quantity` 都只能取 1 至 100 的整数，其他请求约束相同。因此 oasdiff 在反向比较中对 `quantity` 的三个报告属于误报。订单缺口、SDK 和三个 GitHub 响应的反例均用独立 JSON Schema 2020-12 校验器复验。结论适用于表中固定输入和命令。 [独立校验方法](technical-notes.md#如何独立复验)

## 复跑仓库里的三个场景

将对应平台的 oasdiff `v1.42.0` 放到 PATH 中。准备 MoonBit 工具链和 Node.js，在仓库根目录运行以下命令。MoonWitness 返回 `1` 表示发现反例。

```sh
moon run cmd/cli -- request examples/orders-old.json examples/orders-new.json /orders post
oasdiff breaking examples/orders-old.json examples/orders-new.json --format json

moon run cmd/cli -- request examples/orders-old.json examples/orders-repaired.json /orders post
oasdiff breaking examples/orders-old.json examples/orders-repaired.json --format json
moon run cmd/cli -- request examples/orders-repaired.json examples/orders-old.json /orders post
oasdiff breaking examples/orders-repaired.json examples/orders-old.json --format json

moon run cmd/cli -- response examples/orders-sdk-old.json examples/orders-sdk-new.json '/orders/{id}' get 200
oasdiff breaking examples/orders-sdk-old.json examples/orders-sdk-new.json --format json
```

## 复跑 GitHub REST 规范

下载固定的 GitHub REST `2022-11-28` 和 `2026-03-10` 规范，保存成以下命令中的文件名。oasdiff 输出整份规范的破坏性报告，可以按表中的 GET 操作查找对应结果。 [固定规范和许可证](openapi-coverage.md#数据来源)

```sh
moon run cmd/cli -- batch github-2022-11-28.json github-2026-03-10.json examples/github-rest-expanded-checks.json
oasdiff breaking github-2022-11-28.json github-2026-03-10.json --format json > oasdiff-github.json

moon build --target js
python -m pip install jsonschema==4.26.0
python tools/verify_example.py _build/js/debug/build/cmd/cli/cli.js
python tools/verify_public_examples.py _build/js/debug/build/cmd/cli/cli.js github-2022-11-28.json github-2026-03-10.json
```
