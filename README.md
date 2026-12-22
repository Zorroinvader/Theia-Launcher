# Theia

A launcher for macOS, built as my own replacement for Spotlight. It starts apps and projects, compares repositories with GitHub and shows open ideas, tasks and appointments from AI chats.

![Theia with current topics and projects](docs/screenshot.jpg)

The screenshot shows sample data. The interface is in German.

## Features

- **Launcher:** Press ⌥ Space anywhere to find apps and projects by prefix, initials or fuzzy match.
- **Projects:** See which GitHub repositories are cloned, how far GitHub and the Mac are apart, and open them in an editor. Updates never overwrite local changes.
- **Inbox and planner:** [Gaia](https://github.com/Zorroinvader/Gaia) suggests open items from chats. You accept or reject each one; accepted items move to the planner, grouped by topic.
- **Plain-language commands:** Fixed rules come first, then Claude Code, and a local Qwen model as a fallback.
- **Widgets** for the Mac desktop and the iPhone. They keep the last known state when Gaia is offline.
- **MCP server** on `127.0.0.1:17321` that offers the same functions to AI assistants.

## Getting started

Requires macOS 14 or newer on Apple silicon, the Xcode command line tools, [pnpm](https://pnpm.io) and the [GitHub CLI](https://cli.github.com).

```bash
gh auth login
git clone https://github.com/Zorroinvader/Theia-Launcher.git && cd Theia-Launcher
(cd ui && pnpm install && pnpm build)
swift run                   # development
./scripts/make-app.sh       # install to ~/Applications/Theia.app
```

Inbox and planner need a running [Gaia](https://github.com/Zorroinvader/Gaia) server. The AI assistants whose notes end up there are connected through [IRIS](https://github.com/Zorroinvader/IRIS). Launcher and projects work without it.

For the iPhone app (iOS 17 or newer), set your own development team in the Xcode project and run `./scripts/make-ios.sh`.

## Architecture

```mermaid
flowchart TB
    USER(["User"])
    AI["AI assistants"]

    subgraph mac["Theia on the Mac"]
        UI["Interface<br/>React in a web view"]
        SHELL["Swift app<br/>hotkey, window, app index"]
        TOOLS["Theia tools<br/>search, projects, inbox, planner"]
        AGENT["Command agent<br/>rules, Claude Code, local Qwen"]
        MCP["Local server, 127.0.0.1<br/>MCP and widget data"]
        WIDGET["Desktop widget"]
    end

    PHONE["iPhone app and widget"]
    GIT["GitHub and local clones"]
    CAL["Apple Calendar"]
    GAIA["Gaia<br/>memory and suggestions"]

    USER -->|"⌥ Space"| SHELL
    SHELL <-->|"messages"| UI
    UI -->|"plain-language command"| AGENT
    AGENT --> TOOLS
    SHELL --> TOOLS
    AI -->|"MCP"| MCP
    MCP --> TOOLS
    WIDGET -->|"HTTP"| MCP
    TOOLS --> GIT
    TOOLS <-->|"inbox, planner, decisions"| GAIA
    CAL -->|"appointments"| SHELL
    SHELL -->|"calendar sync"| GAIA
    PHONE -->|"private network"| GAIA
```

A small Swift app provides window, hotkey and system access. The interface is a React app inside a web view, and both exchange messages. The command agent and external AI assistants use the same set of tools, so a typed command and an MCP call do the same thing.

| Path | Purpose |
|---|---|
| `Sources/Theia/` | Mac app: hotkey, window, app index, Git, MCP server |
| `ui/` | Interface: React, Tailwind CSS, shadcn/ui |
| `Widget/` | Desktop widget (WidgetKit, SwiftUI) |
| `ios/` | iPhone app and widget |
| `scripts/` | Build and install scripts |

## Todos

- Start at login
- Show the state of the Windows PC
- Archive for completed items

## License

No license has been chosen yet. You are welcome to read the code; please ask before reusing it.
