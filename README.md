# MoonWitness

MoonWitness 帮你在 API 发版前发现可能影响旧客户端的变更。它比较新旧两份 OpenAPI 3.1 JSON 规范，检查旧请求还能不能被新版接收、新响应能不能通过旧版校验。发现不兼容时，它会给出一份可复验的 JSON，帮助你在 CI 里定位失败位置和规则。

核心是一个用 MoonBit 实现的 JSON Schema 包含关系求解库。也可以在其他 MoonBit 项目里直接调用它，比较配置文件和 JSON 数据格式的规则变更。

[在线演示](https://hhkaikk.github.io/MoonWitness/) · [技术与来源说明](https://github.com/hhkaikk/MoonWitness/blob/v0.3.0/docs/technical-notes.md) · [真实规范覆盖率](https://github.com/hhkaikk/MoonWitness/blob/v0.3.0/docs/openapi-coverage.md) · [与 oasdiff 的对照实验](https://github.com/hhkaikk/MoonWitness/blob/v0.3.0/docs/oasdiff-comparison.md)

## 快速复现

网页可直接对比两个示例及其修正版。选择「检查我的 API」，可粘贴或选择新旧两份 OpenAPI 3.1 JSON，筛选同一个接口的 JSON 请求或响应，查看并下载检查报告。规范由浏览器本地读取和求解。 [在线演示](https://hhkaikk.github.io/MoonWitness/)

### 后端发版前检查旧请求

```sh
moon run cmd/cli -- demo
```

旧版下单接口接受 1 到 100 件商品。新版范围分成 1–50 和 52–100，漏掉了 51。演示先定位到 `/quantity`，再用补回 51 的规范复跑。

```json
{
  "status": "passed",
  "beforeRepair": {
    "status": "incompatible",
    "witness": {"quantity": 51},
    "diagnostic": {"instancePath": "/quantity", "keyword": "anyOf"}
  },
  "afterRepair": {"status": "compatible"}
}
```

当两次比较都符合预期时，演示返回退出码 `0`。 [旧版规范](examples/orders-old.json) · [漏掉 51 的规范](examples/orders-new.json) · [修正后的规范](examples/orders-repaired.json)

### 维护 SDK 时检查新响应

新版服务端新增 `pending` 状态。响应检查会用旧版规则校验新版可能返回的数据。

```sh
moon run cmd/cli -- response examples/orders-sdk-old.json examples/orders-sdk-new.json '/orders/{id}' get 200
```

```json
{
  "status": "incompatible",
  "witness": {"status": "pending"},
  "diagnostic": {"instancePath": "/status", "keyword": "enum"}
}
```

返回退出码 `1`，表示 `pending` 超出了旧版 SDK 的响应校验规则允许的取值。 [旧版响应规范](examples/orders-sdk-old.json) · [新版响应规范](examples/orders-sdk-new.json)

### 核对配置规则改写前后的取值

旧规则允许整数 1 到 100。新规则把同一范围拆成 1–50 和 51–100。用下面两条命令检查改写前后的规则能否接受彼此允许的值。

```sh
moon run cmd/cli -- schema examples/config-range-old.json examples/config-range-new.json
moon run cmd/cli -- schema examples/config-range-new.json examples/config-range-old.json
```

两次均返回 `{"status":"compatible"}`，退出码为 `0`，说明改写前后接受的值相同。 [旧配置规则](examples/config-range-old.json) · [新配置规则](examples/config-range-new.json)

## 运行示例

多字段示例中，新版删除了自提选项。检查结果会给出完整的旧请求，包含必须填写的 `sku` 和 `quantity`，以及触发不兼容的 `shipping.method`。

```sh
moon run cmd/cli -- request examples/orders-shipping-old.json examples/orders-shipping-new.json /orders post
```

```json
{
  "status": "incompatible",
  "witness": {"sku": "A17", "quantity": 1, "shipping": {"method": "pickup"}},
  "diagnostic": {"instancePath": "/shipping/method", "keyword": "enum"}
}
```

旧版允许备注取 `null`、新版只接受字符串时，可以复现这个变更：

```sh
moon run cmd/cli -- request examples/orders-note-old.json examples/orders-note-new.json /orders post
```

```json
{
  "status": "incompatible",
  "witness": {"notify": false, "note": null},
  "diagnostic": {"instancePath": "/note", "keyword": "type"}
}
```

如果新版把备注的 `maxLength` 从 200 缩到 100，同一个检查会生成一份包含 101 个 `a` 的旧请求，定位在 `note` 字段。

```sh
moon run cmd/cli -- request examples/orders-note-length-old.json examples/orders-note-length-new.json /orders post
```

订单也可以通过组件复用配送地址和配送方式。新版删掉组件中的 `pickup` 后，即使请求体本身的 Schema 没有修改，仍能发现这项变更：

```sh
moon run cmd/cli -- request examples/orders-components-old.json examples/orders-components-new.json /orders post
```

```json
{
  "status": "incompatible",
  "witness": {"backupShipping": {"method": "courier"}, "shipping": {"method": "pickup"}},
  "diagnostic": {"instancePath": "/shipping/method", "keyword": "enum"}
}
```

批量订单至少要有两条明细。即使只有一条触发新版限制，工具也会补齐另一条，生成能够通过旧版校验的完整请求。

```sh
moon run cmd/cli -- request examples/orders-batch-old.json examples/orders-batch-new.json /orders post
```

```json
{
  "status": "incompatible",
  "witness": {"lines": [{"sku": "A17", "quantity": 2}, {"sku": "A17", "quantity": 1}]},
  "diagnostic": {"instancePath": "/lines/0/quantity", "keyword": "const"}
}
```

使用 `schema SOURCE.json TARGET.json` 时检查源 Schema 是否包含于目标 Schema。使用 `request OLD.json NEW.json PATH METHOD` 检查旧请求数据能否被新接口接受。使用 `response OLD.json NEW.json PATH METHOD STATUS` 检查新响应数据能否被旧客户端接受。后两种命令只比较指定位置的 `application/json` 载荷。

退出码分别是 `0` 兼容、`1` 不兼容、`2` 无法判定或输入错误。遇到暂不支持的规则、比较超出工作量预算或反例超出输出预算，会返回带原因的 `unknown`。

`diagnostic.instancePath` 用 JSON Pointer 指向目标 Schema 拒绝的值，空字符串表示反例根部。`keyword` 给出失败的规则。缺少必填属性时，路径指向父对象，`missingProperty` 给出缺失的属性名。响应检查中的目标是旧版响应规则。如果定位超过单独的诊断预算，报告仍会给出判定和反例。

## 批量检查

把 CI 需要保护的请求和响应放入 JSON 清单。方法名使用小写，请求项省略 `status`，响应项填写规范中对应的状态键，例如 `"201"`、`"2XX"` 或 `"default"`。

```json
[
  {"path": "/orders", "method": "post", "kind": "request"},
  {"path": "/orders", "method": "post", "kind": "response", "status": "201"}
]
```

已有两份 OpenAPI 3.1 JSON 规范时，可以先生成候选清单。

```sh
moon run cmd/cli -- discover old.json new.json > checks.json
```

在 Windows PowerShell 5.1 中，可用 `moon run cmd/cli -- discover old.json new.json | Out-File -Encoding utf8 checks.json` 保存清单。

`discover` 列出两版共有、且两边都能取得 `application/json` Schema 的请求与响应。响应按两版共有的状态键匹配，请求体和响应体的组件引用需能在同文档解析。筛选后保留至少一项再交给 `batch`。Schema 引用的解析和兼容性判定由批量检查完成。

```sh
moon run cmd/cli -- batch old.json new.json checks.json
```

每份规范只解析一次。报告按清单顺序返回结果，`summary` 汇总三类判定，`checks` 中每项保留自己的反例或原因。只要有一项不兼容，退出码为 `1`。其余情况下，有无法判定的项时返回 `2`，全部兼容时返回 `0`。

[GitHub Actions 接入示例](examples/github-actions/README.md) 比较 PR 合并后的规范和基准分支上的规范，在运行摘要中显示失败位置和规则，并将完整 JSON 报告保存为附件。

## 在 MoonBit 项目中调用

在消费方工程目录安装与 GitHub `v0.3.0` 对应的包。 [Mooncakes 包](https://mooncakes.io/docs/hhkaikk/moonwitness@0.3.0) · [GitHub Release](https://github.com/hhkaikk/MoonWitness/releases/tag/v0.3.0) · [MoonBit 包管理说明](https://docs.moonbitlang.com/zh-cn/stable/toolchain/moon/package-manage-tour.html)

```sh
moon add hhkaikk/moonwitness@0.3.0
```

在调用方的 `moon.pkg` 中导入包。

```moonbit
import {
  "hhkaikk/moonwitness" @moonwitness,
}
```

使用源码时，可将两个工程放进同一个 `moon.work`，在消费方的 `moon.mod` 中声明 `hhkaikk/moonwitness@0.3.0` 依赖。 [MoonBit 工作区文档](https://docs.moonbitlang.com/en/latest/toolchain/moon/workspace.html)

```moonbit
fn check_orders(old_spec : String, new_spec : String) -> Array[@moonwitness.ComparisonReport] {
  let checks : Array[@moonwitness.OpenApiCheck] = [
    { path: "/orders", http_method: "post", payload: @moonwitness.Request },
    { path: "/orders", http_method: "post", payload: @moonwitness.Response("201") },
  ]
  @moonwitness.compare_openapi_batch_detailed(old_spec, new_spec, checks)
}
```

可以调用 `discover_openapi_checks(old_spec, new_spec)` 获取候选检查项，筛选后交给批量 API。核心库也可以脱离 OpenAPI 使用。`compare_schemas_detailed(source, target)` 接收两份 JSON Schema，返回判定与可选的拒绝诊断。`compare_schemas`、`compare_openapi` 和 `compare_openapi_batch` 返回 `Verdict`。

## 当前支持范围

- **整数**。支持有界和无界区间、开闭边界、`enum`、`const`、`anyOf` 和 `allOf`。数字常量接受绝对值不超过 9007199254740991 的十进制整数写法。组合规则最多下探 64 层，区间处理超过求解预算时会返回 `unknown`。
- **字符串、布尔值和空值**。支持通过 `enum` 或 `const` 限定取值。字符串支持 `minLength` 和 `maxLength`，按 Unicode 码点计数。`😀` 算一个码点，由 `e` 和组合重音组成的 `é` 算两个码点。长度上下界接受 0 到 9007199254740991 的十进制整数字面量。`pattern` 会返回 `unknown`。
- **普通数字**。支持无数值约束的 `number`，包含整数和小数。为 `number` 添加范围、`enum` 或 `const` 会返回 `unknown`。
- **注解**。按 JSON Schema 2020-12 和 OpenAPI 3.1 的默认校验语义，`format`、`example`、`examples`、`default`、`deprecated`、`readOnly`、`writeOnly`、`contentEncoding` 和 `contentMediaType` 作为注解处理。旧版 `nullable` 布尔字段也作为元数据处理，空值由 `type` 和组合规则决定。格式断言、读写字段限制和编码内容校验可由应用另行验证。声明自定义 Schema 方言时返回 `unknown`。 [JSON Schema 规范](https://json-schema.org/draft/2020-12/json-schema-validation) · [OpenAPI Schema Object](https://spec.openapis.org/oas/v3.1.1#schema-object)
- **可空类型和组合规则**。`type` 数组可表达一个非空类型和可选的 `null`，标量的 `enum` 和 `const` 仍可排除空值。`anyOf` 可表达空值与对象组件等选项的并集，`oneOf` 支持按不同 JSON 类型区分的非空分支。同层的 `type` 可以进一步筛选这些分支，也可以与单分支 `allOf` 取交集。多个同类型对象组成的 `oneOf` 会返回 `unknown`。 [JSON Schema 组合规则](https://json-schema.org/draft/2020-12/json-schema-core#name-keywords-for-applying-subsc)
- **对象**。支持 `properties`、`required`、`additionalProperties`、`minProperties` 和 `maxProperties`。对象 `allOf` 的各分支只接受对象、允许任意额外属性、且各自声明不同属性时，可以合并必填项并取最严格的属性数量上下界。与 `allOf` 同层可声明 `type` 和已支持的注解。数量上下界接受 0 到 9007199254740991 的十进制整数字面量。对象嵌套最多下探 64 层，存在跨字段依赖的规则会返回 `unknown`。
- **数组**。支持 `minItems`、`maxItems`、`prefixItems` 和 `items`，也可在数组中使用已支持的对象或数组规则。长度上下界接受 0 到 9007199254740991 的十进制整数字面量。`prefixItems` 约束固定位置，其后的元素由 `items` 约束。`contains`、`uniqueItems` 和 `unevaluatedItems` 会返回 `unknown`。
- **OpenAPI 3.1**。读取 JSON 格式的文档，按路径、方法及响应状态码选定载荷。支持同文档的请求体、响应体和 Schema 组件引用。Schema 引用可出现在载荷入口、对象属性、`additionalProperties`、数组元素规则和受支持的 `anyOf`、`oneOf`、`allOf` 分支中，目标须为 `#/components/schemas/<名称>`。Schema 的 `$ref` 可以带已支持的注解。外部引用、循环引用、带同级校验关键字的引用、改变引用基地址的 `$id` 和超出展开预算的引用会返回 `unknown`。

## 验证

```sh
moon test
moon build
python -m pip install jsonschema==4.26.0
python tools/verify_example.py _build/js/debug/build/cmd/cli/cli.js
python tools/verify_differential.py _build/js/debug/build/cmd/cli/cli.js
```

用 `node tools/build_playground.mjs` 可以在 `_build/playground-site` 生成网页。它调用 CLI 使用的 MoonBit 接口发现与求解逻辑。`node tools/verify_playground.mjs` 会复验示例、修正版和接口发现。可以下载固定版本的公开规范，在网页里复跑三条历史变更。 [公开 PR 复跑说明](docs/playground-public-cases.md)

示例脚本用独立的 JSON Schema 2020-12 校验器复验三个申报场景。它会穷举订单数量、验证新旧响应对 `pending` 的处理，并核对拆分前后的配置规则。它也复验嵌套字段、可空备注、字符串长度、组件引用和批量明细的反例。差分脚本用固定种子生成规则，穷举能区分这些规则的代表值，并用同一校验器复验每个反例。

## GitHub REST API 验证

使用 GitHub 发布的两份 OpenAPI 3.1 JSON 规范，比较以下 GET 操作的 `200 application/json` 响应。两份文件均固定在公开规范仓库的同一个提交。 [2022-11-28 版](https://raw.githubusercontent.com/github/rest-api-description/b92256ce46b5b43d8b43e016c9a8158167a23b0a/descriptions-next/api.github.com/api.github.com.2022-11-28.json) · [2026-03-10 版](https://raw.githubusercontent.com/github/rest-api-description/b92256ce46b5b43d8b43e016c9a8158167a23b0a/descriptions-next/api.github.com/api.github.com.2026-03-10.json)

| 路径 | 判定 |
| --- | --- |
| `/emojis` | 兼容 |
| `/repos/{owner}/{repo}/topics` | 兼容 |
| `/versions` | 兼容，日期格式和示例是注解 |

将两份规范保存为命令中的文件，运行仓库里的检查清单即可一次复跑这三个响应。预期汇总为 3 项兼容，退出码为 `0`。

```sh
moon run cmd/cli -- batch github-2022-11-28.json github-2026-03-10.json examples/github-rest-checks.json
```

`discover` 从同两份规范生成了 3603 项候选，包含仓库内两个 GitHub REST 验证清单的所有检查。仓库、组织、issue、PR、release 和工作流的 [10 项扩展检查](examples/github-rest-expanded-checks.json) 有 6 项兼容、3 项不兼容、1 项无法判定。仓库详情、PR 列表和组织详情各生成一份响应反例，三份反例均能通过新版校验，并被旧版拒绝。issue 列表的应用所有者字段包含由两个对象组成的 `oneOf`，因此返回 `unknown`。

```sh
python tools/verify_public_examples.py _build/js/debug/build/cmd/cli/cli.js github-2022-11-28.json github-2026-03-10.json
```

## 许可证

[Apache-2.0](LICENSE)
