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

使用 `schema SOURCE.json TARGET.json` 时检查源 Schema 是否包含于目标 Schema。使用 `request OLD.json NEW.json PATH METHOD` 检查旧请求数据能否被新接口接受。使用 `response OLD.json NEW.json PATH METHOD STATUS` 检查新响应数据能否被旧客户端接受。后两种命令只比较指定位置的 `application/json` 载荷。

退出码分别是 `0` 兼容、`1` 不兼容、`2` 无法判定或输入错误。遇到暂不支持的规则会返回带原因的 `unknown`。

## 当前支持范围

- **整数**。支持有界和无界区间、开闭边界、`enum`、`const`、`anyOf` 和 `allOf`。数字常量接受绝对值不超过 9007199254740991 的十进制整数写法。组合规则最多下探 64 层。
- **字符串和对象**。支持通过 `enum` 或 `const` 限定的字符串。对象可声明一个必填的整数或字符串属性，并用布尔型 `additionalProperties` 控制额外属性。
- **OpenAPI 3.1**。读取 JSON 格式的文档，按路径、方法及响应状态码选定载荷。支持直接指向 `components/requestBodies`、`components/responses` 或 `components/schemas` 的同文档引用链。外部引用、带同级关键字的引用以及嵌在属性或组合规则里的引用暂不支持。

## 验证

```sh
moon test
moon build
python -m pip install jsonschema==4.26.0
python tools/verify_example.py _build/js/debug/build/cmd/cli/cli.js
python tools/verify_differential.py _build/js/debug/build/cmd/cli/cli.js
```

示例脚本用独立的 JSON Schema 2020-12 校验器穷举 100 个数量，再检查修复区间后的结果。差分脚本使用固定种子生成规则，穷举能够区分这些规则的代表值，核对包含关系并用同一校验器复验工具返回的每个反例。
