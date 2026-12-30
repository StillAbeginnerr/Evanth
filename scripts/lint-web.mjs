// Lints the JavaScript inside web/*.html with oxlint.
// oxlint reads .js/.ts files, not HTML, so each inline <script> block is copied to a temp .js file
// (padded with blank lines so reported line numbers match the HTML file), then linted.
import { execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync, readdirSync, rmSync, statSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, relative } from "node:path";

const root = new URL("..", import.meta.url).pathname;
const htmlFiles = [];
(function walk(dir) {
  for (const name of readdirSync(dir)) {
    const p = join(dir, name);
    if (statSync(p).isDirectory()) walk(p);
    else if (name.endsWith(".html")) htmlFiles.push(p);
  }
})(join(root, "web"));

const out = mkdtempSync(join(tmpdir(), "jarvis-lint-web-"));
const extracted = [];
for (const file of htmlFiles) {
  const html = readFileSync(file, "utf8");
  const re = /<script(?![^>]*\bsrc=)[^>]*>([\s\S]*?)<\/script>/gi;
  let m;
  let n = 0;
  while ((m = re.exec(html))) {
    const before = html.slice(0, m.index + m[0].indexOf(">") + 1);
    const pad = "\n".repeat(before.split("\n").length - 1);
    const name = relative(root, file).replaceAll("/", "__") + `.${n++}.js`;
    writeFileSync(join(out, name), pad + m[1]);
    extracted.push(name);
  }
}

if (extracted.length === 0) {
  console.log("lint:web: no inline scripts found");
  process.exit(0);
}

let code = 0;
try {
  report(execFileSync("npx", ["oxlint", "-c", join(root, ".oxlintrc.json"), out], { encoding: "utf8" }));
} catch (e) {
  report(String(e.stdout ?? ""));
  code = e.status ?? 1;
}

// Point findings back at the real page: <tmp>/web__index.html.1.js:12:3 -> web/index.html:12:3
function report(text) {
  process.stdout.write(
    text.replace(new RegExp(out.replace(/[.*+?^${}()|[\]\\]/g, "\\$&") + "/([^:\\s]+?)\\.\\d+\\.js", "g"), (_, f) =>
      f.replaceAll("__", "/"),
    ),
  );
}
console.log(`lint:web: checked ${extracted.length} inline script(s) in ${htmlFiles.length} page(s)`);
rmSync(out, { recursive: true, force: true });
process.exit(code);
