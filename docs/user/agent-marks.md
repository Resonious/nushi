# Agent marks

Where each agent's mark comes from, and its terms.

## Agent marks (2026-10-25)

One mark per agent wherever a chat's agent shows (`app/lib/agents/agent_mark.dart`), drawn from paths bundled in the source; nothing is fetched. An agent without one gets its initial on a rounded square.

Each mark is in its agent's own color (2026-11-03), a token per theme in `app/lib/theme/tokens.dart`, at least 3:1 on the sidebar, a selected row and the header: Claude's in Anthropic's (`claude`), Ante's in its logo's gold, Pi's in the blue of its logo's middle piece, PiG's in its pig's pink, oh-my-pi's π in the text's color with its plug in the logo's orange; the dark theme's are the logos' own colors, the light theme's darker shades of them. Codex's Blossom stays in the text's color, as OpenAI draws it in black or white, and so does OpenCode's O, as OpenCode draws it in one dark or light ink, the block inside it the same color at 28%. An archived chat's mark is muted, all in one color.

| Agent | Source | Terms |
|---|---|---|
| Claude | the ACP registry's `claude-acp.svg` (`cdn.agentclientprotocol.com/registry/v1/latest/`; the registry repository is Apache-2.0, its Claude entry says "proprietary"), numbers rounded to 0.1 of its 1200 box | The Claude mark is Anthropic's trademark. Anthropic's trademark guidelines (anthropic.com/legal/trademark-guidelines) allow use only as Anthropic permits, with no change of color, font or proportion, and nothing that implies endorsement. The registry itself serves it in one color (`currentColor`) for ACP clients to show; drawn in Anthropic's own color, it's in its color, not a changed one. |
| Codex | the registry's `codex-acp.svg` (codex-acp is Apache-2.0) | The OpenAI Blossom, OpenAI's trademark, under OpenAI's brand guidelines (openai.com/brand; the page answered 403, so not read). |
| Ante | `docs-site/static/assets/ante.png` in AntigmaLabs/ante (its docs' logo, a gradient from gold `#FDA800` to brick `#A5392A`), redrawn as its rows of pixels | The repository is Apache-2.0, which grants no trademark rights (§6). |
| oh-my-pi | `assets/icon.svg` in can1357/oh-my-pi (MIT): the π (`#fafafa`) with a plug (`#f97316`), its two decorative dots left out (too small at a mark's size) | MIT for the file; the mark is the project's. |
| Pi | `logo.svg` from pi.dev (the logo in earendil-works/pi's README; its pieces `#F09082`, `#4D9ABF`, `#F1BE58`), its three pieces in one color, the middle one's | The repository is MIT; no brand policy found. |
| PiG | the pig head its terminal draws (`pigMascot`, a 16×14 sprite in `coding/piglogin/art.go` of MichaelKinsy/PiG), in its pink (`#FFA8B7`) with the eyes and snout cut out | MIT (the repository's `REUSE.toml` puts `coding/**` under MIT, Michael Kinsy and Mario Zechner); no brand policy found. The project banner (`docs/assets`) is MIT and CC-BY-4.0 (it holds the Go gopher) and isn't used. |
| OpenCode | `packages/identity/mark.svg` in anomalyco/opencode (its square mark: a white O with a gray `#5A5858` block inside, on a near-black `#131010` square), the O's and the block's paths as they are, without the square; the block in the O's color at 28%, as its brand page's one-color logo for dark backgrounds draws it (`opencode-logo-transparent-dark.svg`; the one for light backgrounds has it at 20%) | The repository is MIT (Copyright (c) 2025 opencode). Its brand page (read in the repository, `services/site/src/lib/brand-content.ts`) says OpenCode and the OpenCode logo are trademarks of Anomaly, not to be used to suggest Anomaly endorses or sponsors you, in a product or company name, or on merchandise without permission, and asks that the logo keep its 4:5 shape and not be recolored in new colors or one bright color. Here it keeps its shape and is in the text's color, a dark or light gray as its own ink is, not that ink's exact value. |

Each mark only names the agent beside a chat (nominative use); none stands for Nushi. That's fine for a personal app; before Nushi is published, ask Anthropic, OpenAI and Anomaly, or drop their entries from `_marks` (each then shows its monogram).
