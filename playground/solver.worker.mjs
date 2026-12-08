import { comparePayload, discoverPayloads } from "./moonwitness.mjs?v=2";

async function readDocument(input) {
  if (typeof input === "string") return { text: input.replace(/^\uFEFF/, "") };

  let bytes;
  try {
    bytes = await input.arrayBuffer();
  } catch {
    return { error: "的文件无法读取，请重新选择。" };
  }

  try {
    return { text: new TextDecoder("utf-8", { fatal: true }).decode(bytes) };
  } catch {
    return { error: "的文件编码无效，请另存为 UTF-8 JSON。" };
  }
}

self.onmessage = async ({ data }) => {
  const { oldInput, newInput, check } = data;
  try {
    const [old, next] = await Promise.all([readDocument(oldInput), readDocument(newInput)]);
    if (old.error || next.error) {
      self.postMessage({ failure: old.error ?? next.error, side: old.error ? "old" : "new" });
      return;
    }

    const json = check
      ? comparePayload(old.text, next.text, check.path, check.method, check.status ?? "")
      : discoverPayloads(old.text, next.text);
    self.postMessage({ result: JSON.parse(json) });
  } catch (error) {
    console.error(error);
    self.postMessage({ failure: "运行检查失败，请重新载入后再试。" });
  }
};
