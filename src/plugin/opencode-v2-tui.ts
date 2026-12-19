import type { KeyEvent, RGBA } from "@opentui/core";
import type { JSX } from "@opentui/solid";

interface KeymapCommand {
  readonly id: string;
  readonly title: string;
  readonly group: string;
  readonly palette: true;
  readonly slash: { readonly name: string };
  readonly run: (input?: string, event?: KeyEvent) => void | false | Promise<void>;
}

interface DialogSelectOptions<Value> {
  readonly title: string;
  readonly placeholder?: string;
  readonly current?: Value;
  readonly options: readonly {
    readonly title: string;
    readonly value: Value;
    readonly description?: string;
    readonly category?: string;
    readonly disabled?: boolean;
  }[];
}

// Subset of the OpenCode v2.5.1 TUI context used by JCE.
export interface V2TuiContext {
  readonly location: { readonly directory: string; readonly workspaceID?: string } | undefined;
  readonly client: {
    readonly model: {
      readonly list: (input: {
        readonly location: V2TuiContext["location"];
        readonly types: readonly "chat"[];
      }) => Promise<{ readonly data: readonly { readonly id: string; readonly providerID: string }[] }>;
    };
  };
  readonly keymap: {
    layer(factory: () => { readonly mode: "global"; readonly commands: readonly KeymapCommand[] }): void;
  };
  readonly theme: { readonly text: { readonly muted: RGBA } };
  readonly ui: {
    readonly dialog: { select<Value>(options: DialogSelectOptions<Value>): Promise<Value | undefined> };
    readonly toast: { show(options: { readonly message: string; readonly variant: "success" }): void };
    readonly slot: (claim: {
      readonly append: "sidebar.content";
      readonly render: (input: { readonly sessionID: string }) => JSX.Element;
    }) => () => void;
  };
}
