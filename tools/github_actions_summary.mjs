import { appendFileSync, readFileSync } from 'node:fs';

const maxRows = 25;
const maxFieldLength = 160;
const title = '## MoonWitness OpenAPI 兼容性';
const empty = '—';

function cell(value, preserveSpaces = false) {
  if (typeof value !== 'string') return empty;
  if (value === '') return '空字符串';

  const truncated = value.length > maxFieldLength;
  const prefix = value.slice(0, maxFieldLength);
  // Make line breaks and bidi controls visible before escaping GFM delimiters.
  const visible = prefix
    .replace(/[\p{Cc}\p{Cs}\u061c\u200e\u200f\u2028-\u202e\u2066-\u2069]/gu,
      (character) => `\\u${character.charCodeAt(0).toString(16).padStart(4, '0')}`);
  const escaped = visible.replace(/[^\p{L}\p{M}\p{N} ]/gu,
    (character) => `&#${character.codePointAt(0)};`);
  const content = preserveSpaces ? escaped.replace(/ /g, '&#160;') : escaped;
  return content + (truncated ? '…' : '');
}

function formatCheck(check) {
  const { verdict } = check;
  const incompatible = verdict.status === 'incompatible';
  const diagnostic = incompatible ? verdict.diagnostic : undefined;
  const payload = check.kind === 'response' ? `响应（${cell(check.status)}）` : '请求';
  const location = diagnostic?.instancePath === '' ? '根（空 JSON Pointer）' : cell(diagnostic?.instancePath, true);
  let detail = empty;
  if (!incompatible) {
    detail = cell(verdict.reason);
  } else if (typeof diagnostic?.missingProperty === 'string') {
    detail = `缺失属性 ${cell(diagnostic.missingProperty, true)}`;
  }
  return `| ${cell(check.method).toUpperCase()} ${cell(check.path, true)} | ${payload} | ${incompatible ? '不兼容' : '无法判定'} | ${location} | ${cell(diagnostic?.keyword)} | ${detail} |`;
}

function formatReport(report) {
  const lines = [title, ''];
  if (!Array.isArray(report?.checks)) {
    lines.push(`无法判定。${cell(report?.reason)}`);
    return lines.join('\n');
  }

  const { compatible, incompatible, unknown } = report.summary ?? {};
  if ([compatible, incompatible, unknown].every((count) => Number.isSafeInteger(count) && count >= 0)) {
    lines.push(`兼容 ${compatible} 项，不兼容 ${incompatible} 项，无法判定 ${unknown} 项。`, '');
  }

  const rows = [];
  let omitted = 0;
  for (const check of report.checks) {
    const status = check?.verdict?.status;
    if (status !== 'incompatible' && status !== 'unknown') continue;
    if (rows.length >= maxRows) {
      omitted += 1;
      continue;
    }
    rows.push(formatCheck(check));
  }
  if (!rows.length) return lines.join('\n');

  lines.push(
    '| 操作 | 载荷 | 判定 | JSON Pointer | 关键字 | 详情 |',
    '| --- | --- | --- | --- | --- | --- |',
    ...rows,
  );
  if (omitted) lines.push('', `摘要省略了 ${omitted} 项。`);
  lines.push('', '完整检查和反例见 `moonwitness-report` 工件。');
  return lines.join('\n');
}

let markdown;
try {
  markdown = formatReport(JSON.parse(readFileSync(process.argv[2], 'utf8')));
} catch {
  markdown = `${title}\n\n无法读取 JSON 报告。请查看兼容性检查步骤的日志。`;
}

if (process.env.GITHUB_STEP_SUMMARY) {
  appendFileSync(process.env.GITHUB_STEP_SUMMARY, `${markdown}\n`, 'utf8');
} else {
  process.stdout.write(`${markdown}\n`);
}
