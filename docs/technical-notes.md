# 技术与来源说明

MoonWitness 把兼容性检查写成一个集合问题。只要能找到一份 JSON，源 Schema 接受它、目标 Schema 拒绝它，就能用这份数据复现不兼容。检查请求时，源是旧版 Schema，因为升级服务后仍要接收原来的请求。检查响应时，源是新版 Schema，因为旧客户端要能接收新版服务返回的数据。OpenAPI 入口按路径、方法和状态键取出 `application/json` 的 Schema，再调用同一个 MoonBit 求解器。 [OpenAPI 入口](../openapi.mbt)

## 求解器怎么找反例

1. **先把 Schema 转成可比较的结构。** 求解器把整数规则表示成区间，字符串规则表示成允许的长度或具体值，对象和数组保留各字段或位置的子规则。对象 `allOf` 的各分支允许任意额外属性、且各自声明不同属性时，求解器可合并字段规则、必填项和属性数量上下界。 [Schema 编译与比较](../schema.mbt) · [对象规则](../object.mbt)
2. **寻找源规则允许、但目标规则排除的值。** 例如，整数的 `anyOf` 对应区间并集。扫描目标区间时，遇到 `1–50` 和 `52–100` 之间的空隙，就能直接取出 `51`。对于对象，求解器会检查字段数量、必填项与字段值，再按源规则补齐反例。对于数组，它会检查长度、逐个比较受 `prefixItems` 约束的位置，并比较一次共用的尾部 `items` 规则。 [区间](../interval.mbt) · [对象](../object.mbt) · [数组](../array.mbt)
3. **用目标 Schema 定位拒绝原因。** 生成反例后，详细报告会沿着目标规则检查反例，给出失败的关键字和 JSON Pointer。遇到缺失的必填属性时，还会报告该属性名。诊断有独立预算，超出时仍会返回已生成的反例。 [拒绝诊断](../diagnostic.mbt)

## 什么时候返回 `unknown`

在支持范围内排除所有反例才会返回 `compatible`。找到可以输出的反例时返回 `incompatible`。输入无法解析、遇到未支持的规则，或超过引用展开、求解或反例输出的预算时，返回 `unknown`，并给出原因。正则 `pattern`、由多个同类型对象组成的 `oneOf`、外部或循环引用都属于当前的限制。默认方言中的 `format` 按注解处理。 [完整支持范围](../README.md#当前支持范围)

## 如何独立复验

- 示例脚本把 CLI 返回的反例交给 Python 的 `Draft202012Validator`，分别检查源 Schema 接受、目标 Schema 拒绝，并核对订单修复及配置改写的结果。 [示例脚本](../tools/verify_example.py)
- 差分脚本用固定种子生成 Schema 对，对每组使用能区分所生成规则的代表值，并复验 MoonWitness 给出的具体反例。GitHub Actions 运行这两套脚本，也在 JavaScript 和 Wasm GC 后端运行单元测试。 [差分脚本](../tools/verify_differential.py) · [CI 配置](https://github.com/hhkaikk/MoonWitness/blob/v0.3.0/.github/workflows/test.yml)
- 真实规范的检查脚本使用固定版本的 GitHub REST 规范，核对候选清单、两组批量判定和三个响应反例，并与独立校验器给出的失败位置和关键字对照。 [真实规范检查](../tools/verify_public_examples.py) · [复现步骤](../README.md#github-rest-api-验证)
- 覆盖率脚本会跑完 `discover` 生成的候选，统计可判定的比例和 `unknown` 的原因，并独立复验所有反例。 [固定样本与复现命令](openapi-coverage.md)
- 对照实验使用同一对 OpenAPI 文件运行 MoonWitness 和 oasdiff，列出相同载荷位置的报告与复验结果。 [对照结果与命令](oasdiff-comparison.md)

## 来源与许可证

- MoonWitness 的 MoonBit 求解器、OpenAPI 入口及订单和配置样例随本项目按 Apache-2.0 发布。订单和配置样例为验证场景构造。 [项目许可证](../LICENSE)
- GitHub REST API 验证使用 GitHub 发布的 `2022-11-28` 和 `2026-03-10` 两个 API 版本的 OpenAPI 3.1 JSON 文件，均固定在上游提交 `b92256ce46b5b43d8b43e016c9a8158167a23b0a`，上游使用 MIT 许可证。运行验证时从上游下载完整文件，MoonWitness 仓库和 Mooncakes 包中保存检查清单与脚本。 [旧版规范](https://raw.githubusercontent.com/github/rest-api-description/b92256ce46b5b43d8b43e016c9a8158167a23b0a/descriptions-next/api.github.com/api.github.com.2022-11-28.json) · [新版规范](https://raw.githubusercontent.com/github/rest-api-description/b92256ce46b5b43d8b43e016c9a8158167a23b0a/descriptions-next/api.github.com/api.github.com.2026-03-10.json) · [上游许可证](https://github.com/github/rest-api-description/blob/b92256ce46b5b43d8b43e016c9a8158167a23b0a/LICENSE.md)
- 独立校验使用 MIT 许可的 Python `jsonschema 4.26.0`，由验证脚本调用。MoonBit 库和 CLI 可单独运行。 [jsonschema 4.26.0](https://pypi.org/project/jsonschema/4.26.0/)
- 规则语义以 JSON Schema Draft 2020-12 和 OpenAPI 3.1 为准。JSON Schema 的包含关系和反例生成已有公开研究。MoonWitness 提供可由其他 MoonBit 项目直接调用的实现，并将载荷方向、批量检查与反例诊断接进 CLI 和 CI。 [JSON Schema](https://json-schema.org/draft/2020-12) · [OpenAPI 3.1](https://spec.openapis.org/oas/v3.1.0) · [包含关系研究](https://doi.org/10.1145/3460319.3464796) · [反例生成研究](https://arxiv.org/abs/2202.12849)
