import assert from "node:assert/strict";
import { mkdtempSync, readFileSync, realpathSync, rmSync, writeFileSync } from "node:fs";
import { isAbsolute, join, relative, sep } from "node:path";
import { pathToFileURL } from "node:url";

const pass = process.argv[2];
assert(pass === "1" || pass === "2");
const { XDG_CONFIG_HOME, RUNNER_TEMP, OPENCODE_JCE_OPENCODE_MAJOR, JCE_SMOKE_OPENCODE } = process.env;
assert(XDG_CONFIG_HOME && RUNNER_TEMP);
const tempDir = realpathSync(RUNNER_TEMP);
function assertScratch(path: string) {
  const scratch = relative(tempDir, realpathSync(path));
  assert(scratch && !isAbsolute(scratch) && scratch !== ".." && !scratch.startsWith(`..${sep}`),
    "Smoke config must be under RUNNER_TEMP");
}
assert(OPENCODE_JCE_OPENCODE_MAJOR === "1" || OPENCODE_JCE_OPENCODE_MAJOR === "2");
const v2 = OPENCODE_JCE_OPENCODE_MAJOR === "2";
const configDir = join(XDG_CONFIG_HOME, "opencode");
const configFile = join(configDir, "opencode.json");
const tuiFile = join(configDir, v2 ? "cli.json" : "tui.json");
assertScratch(configFile);
assertScratch(tuiFile);
const config = JSON.parse(readFileSync(configFile, "utf8"));
const tui = JSON.parse(readFileSync(tuiFile, "utf8"));
const cli = join(configDir, "cli");
const serverTarget = v2 ? cli : join(cli, "src/plugin/index.ts");
assert.deepEqual(v2 ? config.plugins : config.plugin, [pathToFileURL(serverTarget).href]);
if (v2) assert.equal(tui.plugins, undefined);
else assert.deepEqual(tui.plugin, [pathToFileURL(join(cli, "src/plugin/tui.tsx")).href]);

const installed = Bun.spawnSync([process.execPath, join(cli, "src/index.ts"), "validate"], { cwd: cli });
assert.equal(installed.exitCode, 0, `${installed.stdout}\n${installed.stderr}`);
const name = "installer-smoke-user-agent";
if (pass === "1") config[v2 ? "agents" : "agent"][name] = { description: "Preserve on reinstall", mode: "subagent" };
else assert.equal(config[v2 ? "agents" : "agent"][name]?.description, "Preserve on reinstall");
const original = JSON.stringify(config, null, 2) + "\n";
const cwd = mkdtempSync(join(RUNNER_TEMP, "jce-plugin-smoke-"));
const opencode = JCE_SMOKE_OPENCODE ?? join(RUNNER_TEMP, "opencode-host", "node_modules",
  v2 ? "@opencode/cli" : "opencode-ai", "bin", "opencode.exe");
const password = "isolated-jce-smoke";
let stderr = Promise.resolve("");
let output = "";
try {
  // Isolate plugin activation from external MCP credentials and processes.
  config.mcp = v2 ? { servers: {} } : {};
  writeFileSync(configFile, JSON.stringify(config));
  const child = Bun.spawn([opencode, "--print-logs", "serve", "--hostname", "127.0.0.1", "--port", "0"], {
    cwd, stdout: "pipe", stderr: "pipe",
    env: { ...process.env, OPENCODE_PASSWORD: password, OPENCODE_SERVER_PASSWORD: password, OPENCODE_DISABLE_LSP: "true" },
  });
  stderr = new Response(child.stderr).text();
  const timer = setTimeout(() => child.kill(), 180_000);
  try {
    let url: string | undefined;
    for await (const chunk of child.stdout) {
      output += Buffer.from(chunk).toString("utf8");
      url = output.match(/http:\/\/127\.0\.0\.1:\d+/)?.[0];
      if (url) break;
    }
    assert(url, "OpenCode did not announce its local server URL");
    const get = async (route: string, cwdParam = false) => {
      const target = new URL(route, url);
      if (cwdParam) target.searchParams.set("location[directory]", cwd);
      const response = await fetch(target, {
        headers: { Authorization: `Basic ${Buffer.from(`opencode:${password}`).toString("base64")}` },
        signal: AbortSignal.timeout(150_000),
      });
      assert(response.ok, `${route}: HTTP ${response.status}`);
      return response.json();
    };
    if (v2) {
      // V2 watches and loads local packages asynchronously after serving starts.
      let jce = [];
      const deadline = Date.now() + 120_000;
      do {
        const { data } = await get("/api/plugin", true);
        jce = data.filter((plugin: { id: string }) => plugin.id === "opencode-jce");
        if (jce.length) break;
        await Bun.sleep(500);
      } while (Date.now() < deadline);
      assert.equal(jce.length, 1, "Expected exactly one JCE server plugin");
      assert.equal(jce[0].state.status, "active", JSON.stringify(jce[0].state));
    } else {
      const ids = await get("/experimental/tool/ids");
      for (const id of ["dispatch", "bg_collect", "jce_workflow", "android_logcat"]) assert(ids.includes(id), `Missing V1 tool ${id}`);
    }
    const agents = await get(v2 ? "/api/agent" : "/agent", v2);
    assert((v2 ? agents.data : agents).some((agent: { id?: string; name?: string }) =>
      (v2 ? agent.id : agent.name) === "jce-worker"), "JCE agent is not available");
  } finally {
    clearTimeout(timer);
    child.kill();
    await child.exited;
  }
  assert.doesNotMatch(await stderr, /Skipping invalid tool registration[^\n]*name=(dispatch|bg_collect|jce_workflow|android_logcat)\b/);
  console.log(`OpenCode V${OPENCODE_JCE_OPENCODE_MAJOR}: pass ${pass}, config and plugin activation verified`);
} catch (error) {
  console.error((output + await stderr).slice(-6000));
  throw error;
} finally {
  writeFileSync(configFile, original);
  rmSync(cwd, { recursive: true, force: true });
}

if (pass === "1") {
  // Reinstall must normalize registrations left by older installers.
  const prior = JSON.parse(original);
  if (v2) {
    prior.plugins.push(pathToFileURL(join(configDir, "cli-v2")).href);
    tui.plugins = [pathToFileURL(cli).href];
  } else {
    prior.plugin = [serverTarget];
    tui.plugin = [join(cli, "src/plugin/tui.tsx")];
  }
  writeFileSync(configFile, JSON.stringify(prior, null, 2) + "\n");
  writeFileSync(tuiFile, JSON.stringify(tui, null, 2) + "\n");
}
