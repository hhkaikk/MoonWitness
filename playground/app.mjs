const byId = (name) => document.getElementById(name);
const caseButtons = [...document.querySelectorAll("[data-case]")];
const originalButton = byId("run-original");
const fixedButton = byId("run-fixed");
const labels = {
  orders: {
    title: "拆分订单数量区间",
    description: "新版把 1–100 拆成两段，漏掉了 51。修正版补回这个数量。",
    incompatible: "旧版会接收这份请求，新版会在 quantity 校验时拒绝它。",
    compatible: "旧版允许的订单数量都能通过修正版校验。",
  },
  sdk: {
    title: "新响应新增状态",
    description: "新版服务会返回 pending。修正版恢复旧版约定的状态集合。",
    incompatible: "新版可以发出这个响应，但旧版枚举不接受 pending。",
    compatible: "修正版可能发出的响应都能通过旧版校验。",
  },
};

function propertyRule(spec, variant) {
  const operation = spec.paths[variant.path][variant.method];
  const body = variant.responseStatus
    ? operation.responses[variant.responseStatus]
    : operation.requestBody;
  return body.content["application/json"].schema.properties[variant.property];
}

function displayResult(report, label) {
  const status = byId("verdict");
  const incompatible = report.status === "incompatible";
  status.dataset.status = report.status;
  status.textContent = ({ compatible: "兼容", incompatible: "不兼容" })[report.status] ?? "无法判定";
  byId("result-note").textContent = label[report.status] ?? report.reason;
  byId("counterexample").hidden = !incompatible;
  byId("witness").textContent = incompatible ? JSON.stringify(report.witness, null, 2) : "";
  byId("diagnostic").hidden = !report.diagnostic;
  byId("instance-path").textContent = report.diagnostic?.instancePath || "根节点";
  byId("keyword").textContent = report.diagnostic?.keyword ?? "";
}

async function start() {
  const [{ comparePayload }, response] = await Promise.all([
    import("./moonwitness.mjs"),
    fetch("./cases.json"),
  ]);
  if (!response.ok) throw new Error("Example data could not be loaded");
  const cases = await response.json();
  let current = "orders";

  function run(fixed) {
    const variant = cases[current];
    const label = labels[current];
    const revision = fixed ? variant.fixedSpec : variant.newSpec;
    byId("endpoint").textContent = [
      variant.method.toUpperCase(), variant.path, variant.responseStatus,
    ].filter(Boolean).join(" ");
    byId("case-title").textContent = label.title;
    byId("case-description").textContent = label.description;
    byId("target-label").textContent = fixed ? "修正版规则" : "新版规则";
    byId("old-rule").textContent = JSON.stringify(propertyRule(variant.oldSpec, variant), null, 2);
    byId("new-rule").textContent = JSON.stringify(propertyRule(revision, variant), null, 2);
    byId("rule-pair").hidden = false;
    originalButton.setAttribute("aria-pressed", String(!fixed));
    fixedButton.setAttribute("aria-pressed", String(fixed));
    for (const button of caseButtons) {
      button.setAttribute("aria-pressed", String(button.dataset.case === current));
    }

    try {
      const report = JSON.parse(comparePayload(
        JSON.stringify(variant.oldSpec), JSON.stringify(revision),
        variant.path, variant.method, variant.responseStatus,
      ));
      displayResult(report, label);
    } catch (error) {
      console.error(error);
      displayResult({ status: "unknown", reason: "运行失败，请刷新后重试。" }, label);
    }
  }

  for (const button of caseButtons) {
    button.addEventListener("click", () => {
      current = button.dataset.case;
      run(false);
    });
  }
  originalButton.addEventListener("click", () => run(false));
  fixedButton.addEventListener("click", () => run(true));
  run(false);
  for (const button of [...caseButtons, originalButton, fixedButton]) button.disabled = false;
}

start().catch((error) => {
  console.error(error);
  byId("verdict").textContent = "加载失败";
  byId("result-note").textContent = "请刷新页面后重试。";
});
