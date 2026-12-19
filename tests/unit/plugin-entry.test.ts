import { describe, expect, test } from "bun:test";
import { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "fs";
import { tmpdir } from "os";
import { join } from "path";
import { createRoot } from "solid-js";
import { createEmptyRuntimeState, saveRuntimeState } from "../../src/plugin/lib/runtime-state.ts";

import { createContextBudgetLineSignal, renderContextBudgetLine } from "../../src/plugin/lib/token-savings-sidebar.ts";

type V2Context = Parameters<typeof import("../../src/plugin/index.ts").default.setup>[0];
type ToolEditor = Parameters<Parameters<V2Context["tool"]["transform"]>[0]>[0];
type AfterTool = Parameters<Parameters<V2Context["tool"]["hook"]>[1]>[0];

function fakeTuiApi(root: string) {
  return {
    state: { path: { directory: root, worktree: root } },
  } as any;
}

describe("plugin entry point", () => {
  test("exports a valid V2 Plugin with temporary V1 compatibility", async () => {
    const mod = await import("../../src/plugin/index.ts");
    expect(mod.default).toBeDefined();
    expect(mod.default.id).toBe("opencode-jce");
    expect(typeof mod.default.setup).toBe("function");
    expect(typeof mod.default.server).toBe("function");
    expect((mod.default as any).tui).toBeUndefined();
  }, 15_000);

  test("provides a TUI-only Token Savings module", () => {
    const source = readFileSync(join(process.cwd(), "src", "plugin", "tui.tsx"), "utf8");
    expect(source).toContain('id: "opencode-jce-token-savings"');
    expect(source).toContain("export async function tui");
    expect(readFileSync(join(process.cwd(), "src", "plugin", "lib", "token-savings-sidebar.ts"), "utf8")).toContain("top:");
    expect(source).not.toContain("server:");
  });

  test("V2 tool hook keeps attachments and structured output when it adds a warning", async () => {
    const { default: plugin } = await import("../../src/plugin/index.ts");
    const root = mkdtempSync(join(tmpdir(), "opencode-jce-v2-"));
    const tools: Parameters<ToolEditor["add"]>[0][] = [];
    let after: ((event: AfterTool) => Promise<void>) | undefined;
    const cleanup = await plugin.setup({
      location: { directory: root, project: { canonical: root } },
      agent: { transform: () => {} },
      session: { hook: () => {} },
      tool: {
        transform: (register: (editor: Pick<ToolEditor, "add">) => void) => register({ add: (tool) => { tools.push(tool); } }),
        hook: (_name: string, callback: typeof after) => { after = callback; },
      },
      event: { subscribe: async function* () {} },
    } as unknown as V2Context);
    try {
      expect(tools.find(({ name }) => name === "dispatch")).toMatchObject({
        options: { codemode: false },
        input: { type: "object", required: expect.arrayContaining(["agent", "description", "prompt"]) },
      });
      const file = { type: "file", uri: "file:///example.txt", mime: "text/plain" } as const;
      const result = { content: [file, { type: "text" as const, text: "Plain tool output." }], output: { kept: true } };
      const event = { status: "completed", tool: "read", result } as unknown as AfterTool & { result: typeof result };
      await after!(event);
      expect(event.result).toBe(result);
      const dense = Array.from({ length: 30 }, (_, i) => `// Comment ${i}`).join("\n");
      event.result = { ...result, content: [file, { type: "text", text: dense }] };
      Object.assign(event, { tool: "write", input: { filePath: "example.ts", content: dense } });
      await after!(event);
      expect(event.result.output).toEqual({ kept: true });
      expect(event.result.content[0]).toEqual(file);
      expect(event.result.content[1]).not.toEqual({ type: "text", text: dense });
    } finally {
      await cleanup?.();
      rmSync(root, { recursive: true, force: true });
    }
  });

  test("TUI-only Token Savings module imports without external preload", async () => {
    const mod = await import("../../src/plugin/tui.tsx");
    expect(mod.default.id).toBe("opencode-jce-token-savings");
    expect(typeof mod.default.setup).toBe("function");
    expect(typeof mod.default.tui).toBe("function");
  });

  test("V2 model override only selects a matching chat catalog entry", async () => {
    const { default: plugin } = await import("../../src/plugin/index.ts");
    const root = mkdtempSync(join(tmpdir(), "opencode-jce-v2-model-"));
    const prior = process.env.XDG_CONFIG_HOME;
    const config = join(root, "opencode");
    mkdirSync(config);
    writeFileSync(join(config, "opencode.json"), "{}");
    writeFileSync(join(config, "jce-plugin.json"), JSON.stringify({ agents: { "jce-worker": "test/team/model" } }));
    type Request = { kind: "primary" | "compaction"; agent: string; model: { providerID: string; id: string } };
    let resolveModel: ((request: Request) => Promise<void>) | undefined;
    let cleanup: (() => void) | undefined;
    let calls = 0;
    const catalog = { providerID: "test", id: "team/model", limit: { context: 8192 } };
    process.env.XDG_CONFIG_HOME = root;
    try {
      cleanup = await plugin.setup({
        location: { directory: root, project: { canonical: root } },
        agent: { transform: () => {} },
        session: { hook: (name: string, handler: typeof resolveModel) => { if (name === "experimental.model.resolve") resolveModel = handler; } },
        model: { list: async (request: { types: string[] }) => {
          expect(request.types).toEqual(["chat"]);
          return { data: ++calls === 1 ? [] : [catalog] };
        } },
        tool: { transform: () => {}, hook: () => {} },
        event: { subscribe: async function* () {} },
      } as unknown as Parameters<typeof plugin.setup>[0]);
      const original = { providerID: "original", id: "original" };
      const request: Request = { kind: "primary", agent: "jce-worker", model: original };
      expect(resolveModel).toBeDefined();
      await resolveModel!({ ...request, kind: "compaction" });
      expect(calls).toBe(0);
      await resolveModel!(request);
      expect(request.model).toBe(original);
      await resolveModel!(request);
      expect(request.model).toEqual({ providerID: "test", id: "team/model" });
      expect(calls).toBe(2);
    } finally {
      cleanup?.();
      if (prior === undefined) delete process.env.XDG_CONFIG_HOME;
      else process.env.XDG_CONFIG_HOME = prior;
      rmSync(root, { recursive: true, force: true });
    }
  });

  test("V1 TUI module registers JCE model slash commands", async () => {
    const mod = await import("../../src/plugin/tui.tsx");
    const layers: any[] = [];
    await mod.default.tui({
      keymap: { registerLayer: (layer: any) => layers.push(layer) },
      slots: { register: () => undefined },
    } as any, undefined, {} as any);
    const commands = layers.flatMap((layer) => layer.commands ?? []);
    expect(commands.map((command) => command.slashName)).toContain("jce-models");
    expect(commands.map((command) => command.slashName)).toContain("jce-agent-model");
  });

  test("TUI module registers JCE model slash commands", async () => {
    const mod = await import("../../src/plugin/tui.tsx");
    const layers: any[] = [];
    await mod.default.setup({
      keymap: { layer: (factory: any) => layers.push(factory()) },
      ui: { slot: () => () => undefined },
      theme: { text: { muted: "gray" } },
    } as any);
    const commands = layers.flatMap((layer) => layer.commands ?? []);
    expect(commands.map((command) => command.slash?.name)).toContain("jce-models");
    expect(commands.map((command) => command.slash?.name)).toContain("jce-agent-model");
  });

  test("TUI /jce-models command shows scrollable model list instead of placeholder toast", async () => {
    const mod = await import("../../src/plugin/tui.tsx");
    const layers: any[] = [];
    let select: any;
    await mod.default.setup({
      keymap: { layer: (factory: any) => layers.push(factory()) },
      client: { model: { list: async () => ({ data: [{ providerID: "test", id: "team/model" }] }) } },
      ui: {
        slot: () => () => undefined,
        dialog: { select: async (props: any) => { select = props; } },
      },
      theme: { text: { muted: "gray" } },
    } as any);
    await layers.flatMap((layer) => layer.commands ?? []).find((command) => command.slash?.name === "jce-models")?.run();
    expect(select.title).toBe("JCE Agent Models");
    expect(select.placeholder).toContain("Search models");
    expect(select.options.some((option: any) => option.title === "jce-worker" && option.category === "Agents")).toBe(true);
    expect(select.options.some((option: any) => option.value === "model:test/team/model")).toBe(true);
  });

  test("TUI /jce-agent-model command opens native agent and model pickers", async () => {
    const mod = await import("../../src/plugin/tui.tsx");
    const layers: any[] = [];
    const selects: any[] = [];
    await mod.default.setup({
      keymap: { layer: (factory: any) => layers.push(factory()) },
      client: { model: { list: async () => ({ data: [{ providerID: "test", id: "team/model" }] }) } },
      ui: {
        slot: () => () => undefined,
        dialog: { select: async (props: any) => { selects.push(props); return selects.length === 1 ? "jce-worker" : undefined; } },
        toast: { show: () => undefined },
      },
      theme: { text: { muted: "gray" } },
    } as any);
    await layers.flatMap((layer) => layer.commands ?? []).find((command) => command.slash?.name === "jce-agent-model")?.run();
    expect(selects[0].title).toBe("JCE Agent Model");
    expect(selects[0].placeholder).toContain("Select agent");
    expect(selects[0].options.some((option: any) => option.title === "jce-worker" && option.category === "Agents")).toBe(true);
    expect(selects[1].title).toBe("JCE Agent Model: jce-worker");
    expect(selects[1].options.some((option: any) => option.value === "test/team/model")).toBe(true);
    expect(selects[1].options.some((option: any) => option.value === "default")).toBe(true);
  });

  test("Token Savings line shows diagnostics before budget events", async () => {
    const root = mkdtempSync(join(tmpdir(), "opencode-jce-tui-"));
    try {
      expect(renderContextBudgetLine(fakeTuiApi(root))).toBe("~0 token(s) saved · awaiting budget events");
    } finally {
      rmSync(root, { recursive: true, force: true });
    }
  });

  test("Token Savings signal refreshes from persisted runtime state", async () => {

    const root = mkdtempSync(join(tmpdir(), "opencode-jce-tui-"));
    try {
      const api = fakeTuiApi(root);
      let observed = "";

      await new Promise<void>((resolve) => {
        createRoot((dispose) => {
          const line = createContextBudgetLineSignal(api, 10);
          observed = line();

          const memory = createEmptyRuntimeState("2026-05-14T00:00:00.000Z");
          memory.contextBudgetSummary = {
            originalChars: 100,
            compressedChars: 40,
            estimatedTokensSaved: 15,
            estimatedSavingsPercent: 60,
            tasks: 1,
            byTool: { Read: { originalChars: 100, compressedChars: 40, estimatedTokensSaved: 15, tasks: 1 } },
          };
          saveRuntimeState(root, memory, "2026-05-14T00:00:01.000Z", { preserveWorkflowRuntime: false });

          setTimeout(() => {
            observed = line();
            dispose();
            resolve();
          }, 30);
        });
      });

      expect(observed).toBe("~15 token(s) saved · 1 event(s) · top: Read");
    } finally {
      rmSync(root, { recursive: true, force: true });
    }
  });

  test("server function returns a hooks object", async () => {
    const mod = await import("../../src/plugin/index.ts");
    const hooks = await mod.default.server(
      {
        client: {} as any,
        project: {} as any,
        directory: "/tmp",
        worktree: "/tmp",
        serverUrl: new URL("http://localhost:3000"),
        $: {} as any,
        experimental_workspace: { register: () => {} },
      } as any,
    );
    expect(hooks).toBeDefined();
    expect(typeof hooks).toBe("object");
  });

  test("server exposes jce_workflow tool", async () => {
    const mod = await import("../../src/plugin/index.ts");
    const hooks = await mod.default.server(
      {
        client: {} as any,
        project: {} as any,
        directory: "/tmp",
        worktree: "/tmp",
        serverUrl: new URL("http://localhost:3000"),
        $: {} as any,
        experimental_workspace: { register: () => {} },
      } as any,
    );

    expect(hooks.tool?.jce_workflow).toBeDefined();
  });
});
