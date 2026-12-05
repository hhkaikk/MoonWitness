# MoonWitness

MoonWitness 是一个用 MoonBit 实现的 JSON Schema 包含关系求解库。第一个应用是检查 OpenAPI 3.1 请求体和响应体的兼容性，并在发现不兼容变更时，生成可用独立校验器复验的 JSON 反例。

当前版本为开发原型。

## 要解决的问题

假设旧版下单接口接受 1 到 100 件商品。新版把合法数量分成 1–50 和 52–100 两段。`{"quantity":51}` 就是一个反例：旧版接受，新版拒绝。若第二段从 51 开始，新旧范围相同。

## 运行示例

需要 MoonBit 工具链和 Node.js。在仓库根目录运行：

```sh
moon run cmd/cli -- request examples/orders-old.json examples/orders-new.json /orders post
```

```json
{"status":"incompatible","witness":{"quantity":51}}
```

多字段示例中，新版删除了自提选项。检查结果会给出完整的旧请求，包含必须填写的 `sku` 和 `quantity`，以及触发不兼容的 `shipping.method`。

```sh
moon run cmd/cli -- request examples/orders-shipping-old.json examples/orders-shipping-new.json /orders post
```

```json
{"status":"incompatible","witness":{"sku":"A17","quantity":1,"shipping":{"method":"pickup"}}}
```

旧版允许备注取 `null`、新版只接受字符串时，可以复现这个变更：

```sh
moon run cmd/cli -- request examples/orders-note-old.json examples/orders-note-new.json /orders post
```

```json
{"status":"incompatible","witness":{"notify":false,"note":null}}
```

订单也可以通过组件复用配送地址和配送方式。新版删掉组件中的 `pickup` 后，即使请求体本身的 Schema 没有修改，仍能发现这项变更：

```sh
moon run cmd/cli -- request examples/orders-components-old.json examples/orders-components-new.json /orders post
```

```json
{"status":"incompatible","witness":{"backupShipping":{"method":"courier"},"shipping":{"method":"pickup"}}}
```

使用 `schema SOURCE.json TARGET.json` 时检查源 Schema 是否包含于目标 Schema。使用 `request OLD.json NEW.json PATH METHOD` 检查旧请求数据能否被新接口接受。使用 `response OLD.json NEW.json PATH METHOD STATUS` 检查新响应数据能否被旧客户端接受。后两种命令只比较指定位置的 `application/json` 载荷。

退出码分别是 `0` 兼容、`1` 不兼容、`2` 无法判定或输入错误。遇到暂不支持的规则、比较超出工作量预算或反例超出输出预算，会返回带原因的 `unknown`。

## 当前支持范围

- **整数**。支持有界和无界区间、开闭边界、`enum`、`const`、`anyOf` 和 `allOf`。数字常量接受绝对值不超过 9007199254740991 的十进制整数写法。组合规则最多下探 64 层，区间处理超过求解预算时会返回 `unknown`。
- **字符串、布尔值和空值**。支持普通字符串、`boolean` 和 `null`，以及通过 `enum` 或 `const` 限定这些类型的取值。
- **可空类型**。`type` 数组支持只列 `null`，或一个非空类型和可选的 `null`。对可空标量，同级 `enum` 和 `const` 仍可排除空值。可空类型与同级 `anyOf` 或 `allOf` 组合时会返回 `unknown`。
- **对象**。支持 `properties`、`required` 和 `additionalProperties`，包括多个必填或可选字段、嵌套对象，以及对额外属性值的约束。字段规则可以用上述类型、空 Schema 或布尔 Schema 表示。对象嵌套最多下探 64 层，存在跨字段依赖的规则会返回 `unknown`。
- **OpenAPI 3.1**。读取 JSON 格式的文档，按路径、方法及响应状态码选定载荷。支持同文档的请求体、响应体和 Schema 组件引用。Schema 引用可出现在载荷入口、对象属性、`additionalProperties` 和受支持的 `anyOf`、`allOf` 分支中，目标须为 `#/components/schemas/<名称>`。外部引用、循环引用、带同级关键字的引用、改变引用基地址的 `$id` 和超出展开预算的引用会返回 `unknown`。

## 验证

```sh
moon test
moon build
python -m pip install jsonschema==4.26.0
python tools/verify_example.py _build/js/debug/build/cmd/cli/cli.js
python tools/verify_differential.py _build/js/debug/build/cmd/cli/cli.js
```

示例脚本用独立的 JSON Schema 2020-12 校验器穷举 100 个数量，检查修复区间后的结果，并复验嵌套字段、可空备注和组件引用三组订单反例。差分脚本使用固定种子生成规则，穷举能够区分这些规则的代表值，核对包含关系并用同一校验器复验工具返回的每个反例。
