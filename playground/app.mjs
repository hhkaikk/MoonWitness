import { attachCustomCheck } from "./custom-check.mjs";

const byId = (name) => document.getElementById(name);
const caseButtons = [...document.querySelectorAll("[data-case]")];
const customButton = byId("custom-mode");
const originalButton = byId("run-original");
const fixedButton = byId("run-fixed");
const editButton = byId("edit-example");
const labels = {
  orders: {
    title: "拆分订单数量区间",
    description: "新版把 1–100 拆成两段，漏掉了 51。修正版补回这个数量。",
  },
  sdk: {
    title: "新响应新增状态",
    description: "新版服务会返回 pending。修正版恢复旧版约定的状态集合。",
  },
};
const verdictLabels = {
  compatible: "兼容",
  incompatible: "不兼容",
  unknown: "无法判定",
  ready: "待检查",
  loading: "正在检查",
  error: "检查失败",
};

let activeTask;
let completed;
let cases;
let current = "orders";
let usingRepair = false;

function cancelSolver() {
  activeTask?.();
}

function runSolver(message, onReply) {
  cancelSolver();
  let runner;
  try {
    runner = new Worker(new URL("./solver.worker.mjs", import.meta.url), { type: "module" });
  } catch {
    onReply({ failure: "无法启动浏览器求解器，请重新打开页面后再试。" });
    return;
  }

  function stop() {
    clearTimeout(timer);
    runner.terminate();
    activeTask = undefined;
  }

  function finish(reply) {
    if (activeTask !== stop) return;
    stop();
    onReply(reply);
  }

  const timer = setTimeout(
    () => finish({ failure: "检查超时。可以缩小规范后重试。" }),
    30_000,
  );
  activeTask = stop;
  runner.onmessage = ({ data }) => finish(data);
  runner.onerror = (event) => {
    event.preventDefault();
    finish({ failure: "无法运行浏览器求解器，请重新打开页面后再试。" });
  };
  runner.postMessage(message);
}

function display(status, message, reason = "") {
  completed = undefined;
  const badge = byId("verdict");
  badge.dataset.status = status;
  badge.textContent = verdictLabels[status];
  byId("result-note").textContent = message;
  byId("result-reason").textContent = reason;
  byId("result-reason").hidden = !reason;
  byId("counterexample").hidden = true;
  byId("result-actions").hidden = true;
  byId("copy-note").textContent = "";
  byId("witness").textContent = "";
}

function displayReport(check, report) {
  const responses = check.kind === "response";
  const messages = {
    compatible: responses
      ? "新版允许的 JSON 响应都能通过旧版校验。"
      : "旧版允许的 JSON 请求都能通过新版校验。",
    incompatible: responses
      ? "新版允许这个 JSON 响应，旧版校验会拒绝它。"
      : "旧版允许这个 JSON 请求，新版校验会拒绝它。",
    unknown: "求解器无法判断这个载荷是否兼容。可查看下方的具体原因。",
  };
  let note = messages[report.status];
  if (report.status === "unknown") {
    const sides = responses ? ["新版响应", "旧版响应"] : ["旧版请求", "新版请求"];
    if (report.reason.startsWith("source: ")) {
      note = "求解器无法处理" + sides[0] + "的规则。";
    } else if (report.reason.startsWith("target: ")) {
      note = "求解器无法处理" + sides[1] + "的规则。";
    }
  }
  display(report.status, note, report.reason);
  completed = { ...check, verdict: report };
  byId("result-actions").hidden = false;
  const incompatible = report.status === "incompatible";
  byId("copy-witness").hidden = !incompatible;
  if (!incompatible) return;

  const diagnostic = report.diagnostic;
  byId("counterexample").hidden = false;
  byId("witness").textContent = JSON.stringify(report.witness, null, 2);
  byId("diagnostic").hidden = !diagnostic;
  byId("instance-path").textContent = diagnostic?.instancePath || "根节点";
  byId("keyword").textContent = diagnostic?.missingProperty
    ? diagnostic.keyword + "（缺少 " + diagnostic.missingProperty + "）"
    : diagnostic?.keyword ?? "";
}

byId("copy-witness").addEventListener("click", async () => {
  const report = completed;
  try {
    await navigator.clipboard.writeText(byId("witness").textContent);
    if (completed === report) byId("copy-note").textContent = "已复制";
  } catch {
    if (completed === report) {
      byId("copy-note").textContent = "复制未成功，可选中反例手动复制。";
    }
  }
});

byId("download-report").addEventListener("click", () => {
  const json = JSON.stringify(completed, null, 2) + "\n";
  const url = URL.createObjectURL(new Blob([json], { type: "application/json" }));
  const link = document.createElement("a");
  link.href = url;
  link.download = "moonwitness-report.json";
  document.body.append(link);
  link.click();
  link.remove();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
});

function displayEndpoint(check) {
  byId("endpoint").textContent = check
    ? [check.method.toUpperCase(), check.path, check.status].filter(Boolean).join(" ")
    : "";
}

const custom = attachCustomCheck({
  cancelSolver,
  runSolver,
  display,
  displayReport,
  displayEndpoint,
});

function showMode(mode) {
  cancelSolver();
  const isCustom = mode === "custom";
  byId("workbench").dataset.mode = mode;
  byId("example").hidden = isCustom;
  byId("example-actions").hidden = isCustom;
  byId("custom-form").hidden = !isCustom;
  customButton.setAttribute("aria-pressed", String(isCustom));
  for (const button of caseButtons) {
    button.setAttribute("aria-pressed", String(mode === button.dataset.case));
  }
  if (isCustom) {
    custom.enter();
    return;
  }
  current = mode;
  runExample(false);
}

function propertyRule(spec, variant) {
  const operation = spec.paths[variant.path][variant.method];
  const body = variant.responseStatus
    ? operation.responses[variant.responseStatus]
    : operation.requestBody;
  return body.content["application/json"].schema.properties[variant.property];
}

function runExample(fixed) {
  usingRepair = fixed;
  const variant = cases[current];
  const check = { path: variant.path, method: variant.method, kind: "request" };
  if (variant.responseStatus) {
    check.kind = "response";
    check.status = variant.responseStatus;
  }
  const label = labels[current];
  const revision = fixed ? variant.fixedSpec : variant.newSpec;
  displayEndpoint(check);
  byId("case-title").textContent = label.title;
  byId("case-description").textContent = label.description;
  byId("target-label").textContent = fixed ? "修正版规则" : "新版规则";
  byId("old-rule").textContent = JSON.stringify(propertyRule(variant.oldSpec, variant), null, 2);
  byId("new-rule").textContent = JSON.stringify(propertyRule(revision, variant), null, 2);
  byId("rule-pair").hidden = false;
  originalButton.setAttribute("aria-pressed", String(!fixed));
  fixedButton.setAttribute("aria-pressed", String(fixed));
  display("loading", "正在比较选定的示例。");
  runSolver({
    oldInput: JSON.stringify(variant.oldSpec),
    newInput: JSON.stringify(revision),
    check,
  }, ({ result, failure }) => {
    if (failure) display("error", failure);
    else displayReport(check, result);
  });
}

customButton.disabled = false;
customButton.addEventListener("click", () => {
  if (byId("custom-form").hidden) showMode("custom");
});

async function loadExamples() {
  const response = await fetch("./cases.json");
  if (!response.ok) throw new Error("Example data could not be loaded");
  cases = await response.json();

  for (const button of caseButtons) {
    button.addEventListener("click", () => showMode(button.dataset.case));
  }
  originalButton.addEventListener("click", () => runExample(false));
  fixedButton.addEventListener("click", () => runExample(true));
  editButton.addEventListener("click", () => {
    const variant = cases[current];
    showMode("custom");
    custom.loadExample(variant.oldSpec, usingRepair ? variant.fixedSpec : variant.newSpec);
  });
  for (const button of [...caseButtons, originalButton, fixedButton, editButton]) {
    button.disabled = false;
  }
  if (byId("custom-form").hidden) showMode("orders");
}

loadExamples().catch((error) => {
  console.error(error);
  if (byId("custom-form").hidden) {
    display("error", "示例规范加载失败，可切换到「检查我的 API」。");
  }
});
