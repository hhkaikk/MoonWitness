# 真实 OpenAPI 规范的判定覆盖率

我们用 GitHub REST、Discord 和 Resend 的两份公开规范分别运行 `discover` 和 `batch`。分母是两版共同拥有 `application/json` Schema 的请求和响应检查项。判为 `compatible` 或 `incompatible` 的检查计入可判定项。这个比例描述下表指定规范的候选检查。

## 对比结果

| 规范 | 候选检查 | `v0.2.0` 可判定 | `v0.3.0` 可判定 | 新增可判定 |
| --- | ---: | ---: | ---: | ---: |
| GitHub REST | 3,603 | 3,293（91.40%） | 3,344（92.81%） | 51 |
| Discord | 766 | 40（5.22%） | 293（38.25%） | 253 |
| Resend | 190 | 27（14.21%） | 171（90.00%） | 144 |
| **合计** | **4,559** | **3,360（73.70%）** | **3,808（83.53%）** | **448** |

Resend 的 Schema 大量使用 `example` 注解。Discord 部分响应的 Schema 在 `$ref` 旁写有 `description`，限流响应则用 `allOf` 把通用错误字段和限流字段组合起来。按默认校验语义处理注解，以及合并符合条件的对象分支后，这些检查能继续比较实际约束。 [当前支持范围](../README.md#当前支持范围)

这批规范共生成 121 个反例。独立校验器逐一验证每个反例都被源规则接受、被目标规则拒绝。剩余的 751 项 `unknown` 中，最常见的原因是 Discord 的循环引用（246 项）、`pattern`（206 项）和包含多个同类型对象分支的 `oneOf`（109 项）。每项记录求解器首先遇到的原因。

## 数据来源

规范来自上游固定提交，均按 MIT 许可证发布。下载链接指向实际用于测量的 JSON 文件。

| 数据 | 旧版规范 | 新版规范 | 许可证 |
| --- | --- | --- | --- |
| GitHub REST | [2022-11-28](https://raw.githubusercontent.com/github/rest-api-description/b92256ce46b5b43d8b43e016c9a8158167a23b0a/descriptions-next/api.github.com/api.github.com.2022-11-28.json) | [2026-03-10](https://raw.githubusercontent.com/github/rest-api-description/b92256ce46b5b43d8b43e016c9a8158167a23b0a/descriptions-next/api.github.com/api.github.com.2026-03-10.json) | [MIT](https://github.com/github/rest-api-description/blob/b92256ce46b5b43d8b43e016c9a8158167a23b0a/LICENSE.md) |
| Discord | [2026-10-14](https://raw.githubusercontent.com/discord/discord-api-spec/ed014089afa986f2b532ae081c456a85de074d0c/specs/openapi.json) | [2026-11-24](https://raw.githubusercontent.com/discord/discord-api-spec/654230017d4f5ee3e6a59a769ffc40cf61001e3f/specs/openapi.json) | [MIT](https://github.com/discord/discord-api-spec/blob/654230017d4f5ee3e6a59a769ffc40cf61001e3f/LICENSE) |
| Resend | [2026-10-30](https://raw.githubusercontent.com/resend/resend-openapi/0b2a456ec468f07eb2e6fac73f0a76fb5463823c/resend.json) | [2026-11-27](https://raw.githubusercontent.com/resend/resend-openapi/5ac8a5faa228424374675a9444054cd12aef1c0e/resend.json) | [MIT](https://github.com/resend/resend-openapi/blob/5ac8a5faa228424374675a9444054cd12aef1c0e/LICENSE) |

## 复跑

下载同一行的两份规范并保存为 `old.json` 和 `new.json`。在仓库根目录运行以下命令。

```sh
moon build --target js
python -m pip install jsonschema==4.26.0
python tools/measure_openapi_coverage.py _build/js/debug/build/cmd/cli/cli.js old.json new.json
```

脚本输出三类判定的数量、可判定比例、各类 `unknown` 的次数和独立复验通过的反例数。若要复现基线，将第一个参数替换为从 GitHub `v0.2.0` 源码构建的 CLI 路径。 [测量脚本](../tools/measure_openapi_coverage.py)
