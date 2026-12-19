// Server surface used by JCE, from @opencode/plugin 2.5.1 dist/promise
// declarations and its @opencode/client and @opencode/schema dependencies.
type Registration = { readonly dispose: () => Promise<void> };
type Transform<Editor> = (callback: (editor: Editor) => void) => Promise<Registration>;
type Hook<Events> = <Name extends keyof Events>(
  name: Name,
  callback: (event: Events[Name]) => void | Promise<void>,
) => Promise<Registration>;

interface AgentFields {
  description?: string;
  mode: "primary" | "subagent" | "all";
  system?: string;
}

interface AgentEditor {
  get(id: string): AgentFields | undefined;
  update(id: string, update: (agent: AgentFields) => void): void;
}

interface ModelRef {
  readonly providerID: string;
  readonly id: string;
}

interface CatalogModel extends ModelRef {
  readonly limit: { readonly context: number };
}

interface SessionContext {
  readonly sessionID: string;
  readonly model: ModelRef;
  system: Array<{ type: "text"; text: string }>;
}

interface SessionHooks {
  prompt: { readonly sessionID: string; prompt: { text: string } };
  context: SessionContext;
  compaction: SessionContext;
  "experimental.model.resolve": {
    readonly agent: string;
    readonly kind: "primary" | "compaction" | "title" | "generate";
    model: ModelRef;
  };
}

type SessionMessage = { readonly time: { readonly created: number } } & (
  | {
      readonly type: "assistant";
      readonly content: ReadonlyArray<{ type: "text"; text: string } | { type: "reasoning" | "tool" }>;
      readonly error?: { readonly message: string };
    }
  | { readonly type: "user" | "agent-switched" | "model-switched" | "location-switched" | "synthetic" | "system" | "skill" | "shell" | "compaction" | "idle" }
);

interface SessionDomain {
  readonly create: (input: { parentID?: string; location: { directory: string } }) => Promise<{ id: string }>;
  readonly switchAgent: (input: { sessionID: string; agent: string }) => Promise<void>;
  readonly switchModel: (input: { sessionID: string; model: ModelRef }) => Promise<void>;
  readonly prompt: (input: { sessionID: string; text: string }) => Promise<unknown>;
  readonly wait: (input: { sessionID: string }) => Promise<void>;
  readonly context: (input: { sessionID: string }) => Promise<readonly SessionMessage[]>;
  readonly hook: Hook<SessionHooks>;
}

type ToolMetadata = Readonly<Record<string, unknown>>;
type ToolContent =
  | { readonly type: "text"; readonly text: string }
  | { readonly type: "file"; readonly uri: string; readonly mime: string; readonly name?: string };

export interface V2ToolResult {
  readonly content?: string | readonly ToolContent[];
  readonly metadata?: ToolMetadata;
  readonly output?: unknown;
}

interface ToolContext {
  readonly sessionID: string;
  readonly messageID: string;
  readonly agent: string;
  readonly signal: AbortSignal;
  readonly progress: (metadata: ToolMetadata) => Promise<void>;
}

interface ToolEditor {
  add(tool: {
    readonly name: string;
    readonly description: string;
    readonly input: Record<string, unknown>;
    readonly options: { readonly codemode: false };
    readonly execute: (input: unknown, context: ToolContext) => Promise<Omit<V2ToolResult, "output">>;
  }): void;
}

interface ToolHooks {
  "execute.after": {
    readonly tool: string;
    readonly sessionID: string;
    readonly id: string;
    readonly input: unknown;
  } & ({ readonly status: "completed"; result: V2ToolResult } | { readonly status: "error" });
}

type ServerEvent =
  | { type: "session.created"; data: { sessionID: string; parentID?: string } }
  | { type: "session.deleted"; data: { sessionID: string } }
  | { type: "session.status"; data: { sessionID: string; status: { type: "idle" | "retry" | "busy" } } }
  | { type: "session.step.ended"; data: { tokens: { input: number; output: number; reasoning: number; cache: { read: number; write: number } } } };

export interface V2ServerContext {
  readonly location: {
    readonly directory: string;
    readonly project: { readonly canonical: string };
  };
  readonly agent: { readonly transform: Transform<AgentEditor> };
  readonly session: SessionDomain;
  readonly model: {
    readonly list: (input: { location: { readonly directory: string }; types: readonly ["chat"] }) => Promise<{ data: readonly CatalogModel[] }>;
  };
  readonly tool: { readonly transform: Transform<ToolEditor>; readonly hook: Hook<ToolHooks> };
  readonly event: {
    readonly subscribe: (
      options: { types: readonly ServerEvent["type"][]; signal: AbortSignal },
    ) => AsyncIterable<ServerEvent>;
  };
}

type Cleanup = () => void | Promise<void>;

export interface V2ServerPlugin {
  readonly id: string;
  readonly setup: (context: V2ServerContext) => Cleanup | void | Promise<Cleanup | void>;
}
