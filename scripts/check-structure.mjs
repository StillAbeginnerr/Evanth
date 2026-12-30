// Enforces the checkable rules in docs/rules.md: layout (S1, S2), names (S3), Swift file headers (S4),
// no views in the backend (S5), file length (C2),
// no committed API keys (S7), no print() in app code (C6) and design tokens only (D3).
// Run: npm run lint:structure (also part of npm run check).
import { execFileSync } from "node:child_process";
import { existsSync, readFileSync } from "node:fs";
import { basename, dirname } from "node:path";

const root = new URL("..", import.meta.url).pathname;
const files = execFileSync("git", ["ls-files", "--cached", "--others", "--exclude-standard"], {
  cwd: root,
  encoding: "utf8",
})
  .split("\n")
  .filter(Boolean)
  .filter((f) => !f.startsWith("node_modules/"))
  .filter((f) => existsSync(root + f)); // deleted but not yet staged

const problems = [];
const fail = (file, rule, msg) => problems.push(`${file}: ${rule} ${msg}`);

const topLevel = new Set([
  "mac",
  "ios",
  "web",
  "docs",
  "scripts",
  "README.md",
  "CLAUDE.md",
  "LICENSE",
  "NOTICE",
  "package.json",
  "package-lock.json",
  ".swiftlint.yml",
  ".swift-format",
  ".editorconfig",
  ".prettierrc.json",
  ".prettierignore",
  ".oxlintrc.json",
  ".gitignore",
]);
const kebab = /^[a-z0-9]+(-[a-z0-9]+)*$/;
const xcodeBundle = /\.(xcassets|xcodeproj|xcworkspace)$/;
const pascalSwift = /^[A-Z][A-Za-z0-9]*(\+[A-Za-z0-9]+)?\.swift$/;
const maxSwiftLines = 400;
// Known exceptions to C2, each to be split next; never add to this list without the owner's OK.
const longFiles = new Set(["mac/sources/main.swift"]);
const backendDirs = ["mac/sources/backend/", "ios/app/core/"];
const viewDecl =
  /^\s*(?:private |fileprivate )?(?:struct|final class|class)\s+\w+[^{]*:[^{]*\b(View|NSViewRepresentable|UIViewRepresentable|ViewModifier)\b/;

for (const file of files) {
  const parts = file.split("/");
  const name = basename(file);

  // S1: only known top-level entries.
  if (!topLevel.has(parts[0])) fail(file, "S1", `"${parts[0]}" is not an allowed top-level entry`);

  // S3: folders are kebab-case, except Xcode bundles and anything inside them.
  for (const dir of parts.slice(0, -1)) {
    if (xcodeBundle.test(dir)) break;
    if (!kebab.test(dir)) {
      fail(file, "S3", `folder "${dir}" must be lowercase kebab-case`);
      break;
    }
  }
  if (parts.some((p) => xcodeBundle.test(p))) continue;

  // S2 + S3: Markdown only in docs/, kebab-case.
  if (name.endsWith(".md")) {
    const rootDoc = parts.length === 1 && (name === "README.md" || name === "CLAUDE.md");
    if (!rootDoc && dirname(file) !== "docs") fail(file, "S2", "Markdown belongs in docs/");
    if (!rootDoc && !kebab.test(name.slice(0, -3))) fail(file, "S3", "doc names are lowercase kebab-case");
  }

  // S3: web pages, scripts and web images are kebab-case.
  if (
    /\.(html|mjs|js|sh|jpg|jpeg|png|svg|webp)$/.test(name) &&
    (parts[0] === "web" || parts[0] === "scripts" || name.endsWith(".sh"))
  ) {
    if (!kebab.test(name.replace(/\.[^.]+$/, ""))) fail(file, "S3", "name must be lowercase kebab-case");
  }

  if (!name.endsWith(".swift")) continue;
  if (name !== "main.swift" && !pascalSwift.test(name)) fail(file, "S3", "Swift files are PascalCase");

  const text = readFileSync(root + file, "utf8");
  const lines = text.split("\n");

  // C2: small files.
  if (lines.length - 1 > maxSwiftLines && !longFiles.has(file)) {
    fail(file, "C2", `${lines.length - 1} lines; split it (max ${maxSwiftLines})`);
  }

  // S5: the backend never declares a view.
  if (backendDirs.some((d) => file.startsWith(d))) {
    lines.forEach((line, i) => {
      if (viewDecl.test(line)) fail(`${file}:${i + 1}`, "S5", "views belong in ui/, not the backend");
    });
  }

  // S4: first line says what the file owns.
  if (!lines[0].startsWith("//")) fail(file, "S4", "line 1 must be a // comment saying what the file owns");

  const isTest = parts.includes("tests");
  const isDesign = name === "Design.swift";
  lines.forEach((line, i) => {
    const at = `${file}:${i + 1}`;
    // S7: no real API keys (the "sk-ant-…" placeholder is fine).
    if (/sk-ant-[A-Za-z0-9_-]{20,}/.test(line)) fail(at, "S7", "looks like an API key");
    // C6: no print() in app code.
    if (!isTest && /^\s*print\(/.test(line)) fail(at, "C6", "no print() in app code; use the logs");
    // D3: colours come from Jv.
    if (!isDesign && !line.includes("design-token") && /\b(NS|UI)?Color\(\s*(red|hue|white|hex):/.test(line)) {
      fail(at, "D3", "use a Jv colour token (Design.swift), or mark the line // design-token with the reason");
    }
  });
}

if (problems.length) {
  console.error(problems.join("\n"));
  console.error(`\n${problems.length} rule problem(s). See docs/rules.md.`);
  process.exit(1);
}
console.log(`lint:structure: ${files.length} files follow docs/rules.md`);
