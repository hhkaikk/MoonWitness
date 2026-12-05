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

原型覆盖有界整数、`anyOf`、只有一个必填属性的对象及布尔型 `additionalProperties`。遇到暂不支持的规则会返回带原因的 `unknown`。退出码分别是 `0` 兼容、`1` 不兼容、`2` 无法判定或输入错误。

## 验证

```sh
moon test
moon build
python -m pip install jsonschema==4.26.0
python tools/verify_example.py _build/js/debug/build/cmd/cli/cli.js
```

Python 脚本用独立的 JSON Schema 2020-12 校验器核对反例，穷举示例里的 100 个整数，并验证修复区间后得到兼容结果。

## 首版计划

- 实现可独立调用的 MoonBit 核心库，优先覆盖整数区间、枚举、对象必填字段和有限的组合规则。
- 提供命令行工具，对比两份 OpenAPI 3.1 文档的 JSON 请求体和响应体。请求检查旧版接受而新版拒绝的数据，响应检查新版允许而旧版客户端无法接受的数据。
- 输出兼容、不兼容或无法判定。用独立校验器复验反例，并对小范围输入用穷举核对结论。
