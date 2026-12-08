const byId = (name) => document.getElementById(name);
const maxDocumentSize = 16 * 1024 * 1024;

function labelFor(check) {
  const route = check.method.toUpperCase() + " " + check.path;
  return check.kind === "request" ? route + " · 请求" : route + " · 响应 " + check.status;
}

export function attachCustomCheck({ cancelSolver, runSolver, display, displayReport, displayEndpoint }) {
  const fields = [
    { label: "旧版规范", textarea: byId("old-spec"), file: byId("old-file"), clear: byId("clear-old-file") },
    { label: "新版规范", textarea: byId("new-spec"), file: byId("new-file"), clear: byId("clear-new-file") },
  ];
  const scan = byId("scan");
  const picker = byId("payload-picker");
  const filter = byId("payload-filter");
  const filterField = byId("payload-filter-field");
  const select = byId("payload");
  const compare = byId("compare");
  const note = byId("input-note");
  let documents;
  let checks = [];

  function setNote(text, isError = false) {
    note.textContent = text;
    note.hidden = !text;
    note.dataset.state = isError ? "error" : "";
  }

  function resetDiscovery() {
    cancelSolver();
    documents = undefined;
    checks = [];
    filter.value = "";
    picker.hidden = true;
    select.replaceChildren();
    select.disabled = true;
    compare.disabled = true;
    scan.disabled = false;
    for (const { textarea, file } of fields) {
      textarea.removeAttribute("aria-invalid");
      file.removeAttribute("aria-invalid");
    }
    setNote("");
    displayEndpoint();
    display("ready", "查找两份规范共有的 JSON 请求或响应，再选一项检查。");
  }

  function refreshField(field) {
    const hasFile = field.file.files.length > 0;
    field.textarea.hidden = hasFile;
    field.clear.hidden = !hasFile;
  }

  for (const field of fields) {
    field.textarea.addEventListener("input", resetDiscovery);
    field.file.addEventListener("change", () => {
      refreshField(field);
      resetDiscovery();
    });
    field.clear.addEventListener("click", () => {
      field.file.value = "";
      refreshField(field);
      resetDiscovery();
      field.textarea.focus();
    });
  }

  function invalid(field, text) {
    const control = field.file.files.length > 0 ? field.file : field.textarea;
    control.setAttribute("aria-invalid", "true");
    setNote(text, true);
    control.focus();
  }

  function markFileError(side, failure) {
    const field = fields[side === "old" ? 0 : 1];
    invalid(field, field.label + failure);
  }

  function readField(field) {
    const file = field.file.files[0];
    const text = field.textarea.value;
    const size = file?.size ?? new Blob([text]).size;
    if (size === 0 || (!file && !text.trim())) {
      invalid(field, "请为" + field.label + "粘贴 JSON 或选择文件。");
      return;
    }
    if (size > maxDocumentSize) {
      invalid(field, field.label + "超过 16 MiB，请缩小后重试。");
      return;
    }
    return file ?? text;
  }

  function selectionChanged() {
    cancelSolver();
    const check = checks[select.value];
    compare.disabled = !check;
    displayEndpoint(check);
    display("ready", check ? "已选中载荷，可以检查兼容性。" : "从列表选择一个请求或响应。");
  }

  function renderOptions() {
    const terms = filter.value.trim().toLowerCase().split(/\s+/);
    const previous = select.value;
    const options = [];
    const fragment = document.createDocumentFragment();
    const placeholder = new Option("选择接口与载荷", "");
    placeholder.disabled = true;
    fragment.append(placeholder);
    for (const [index, check] of checks.entries()) {
      const label = labelFor(check);
      const normalized = label.toLowerCase();
      if (!terms.every((term) => normalized.includes(term))) continue;
      const option = new Option(label, String(index));
      options.push(option);
      fragment.append(option);
    }
    if (options.length === 0) placeholder.text = "没有匹配的接口";
    select.replaceChildren(fragment);
    const stillVisible = options.some((option) => option.value === previous);
    select.value = stillVisible ? previous : options.length === 1 ? options[0].value : "";
    select.disabled = options.length === 0;
    return select.value !== previous;
  }

  byId("custom-form").addEventListener("submit", (event) => {
    event.preventDefault();
    resetDiscovery();
    const oldInput = readField(fields[0]);
    if (oldInput === undefined) return;
    const newInput = readField(fields[1]);
    if (newInput === undefined) return;
    documents = { oldInput, newInput };

    scan.disabled = true;
    setNote("正在查找可检查的接口。");
    runSolver(documents, ({ result, failure, side }) => {
      scan.disabled = false;
      if (failure) {
        if (side) markFileError(side, failure);
        else setNote(failure, true);
        return;
      }
      if (result.error) {
        const match = /^(old|new) document: (.+)$/s.exec(result.error);
        if (match) {
          const field = fields[match[1] === "old" ? 0 : 1];
          invalid(field, field.label + "无法解析。 " + match[2]);
        } else {
          setNote(result.error, true);
        }
        return;
      }
      checks = result.checks;
      if (checks.length === 0) {
        setNote("在当前支持范围内，没有找到两版共有的 application/json 请求或响应载荷。");
        return;
      }
      setNote("找到 " + checks.length + " 个可检查的载荷。");
      picker.hidden = false;
      filterField.hidden = checks.length === 1;
      renderOptions();
      selectionChanged();
      (filterField.hidden ? select : filter).focus();
    });
  });

  filter.addEventListener("input", () => {
    if (renderOptions()) selectionChanged();
  });
  filter.addEventListener("keydown", (event) => {
    if (event.key === "Enter") {
      event.preventDefault();
      select.focus();
    }
  });
  select.addEventListener("change", selectionChanged);
  compare.addEventListener("click", () => {
    const check = checks[select.value];
    compare.disabled = true;
    display("loading", "正在比较选定的 JSON 载荷。");
    runSolver({ ...documents, check }, ({ result, failure, side }) => {
      compare.disabled = false;
      if (side) {
        resetDiscovery();
        markFileError(side, failure);
        return;
      }
      if (failure) display("error", failure);
      else displayReport(check, result);
      byId("result-title").focus();
    });
  });

  return {
    enter() {
      scan.disabled = false;
      if (picker.hidden) {
        setNote("");
        displayEndpoint();
        display("ready", "查找两份规范共有的 JSON 请求或响应，再选一项检查。");
      } else {
        selectionChanged();
      }
    },
    loadExample(oldSpec, newSpec) {
      for (const [index, spec] of [oldSpec, newSpec].entries()) {
        const field = fields[index];
        field.file.value = "";
        field.textarea.value = JSON.stringify(spec, null, 2);
        refreshField(field);
      }
      resetDiscovery();
      fields[1].textarea.focus();
    },
  };
}
