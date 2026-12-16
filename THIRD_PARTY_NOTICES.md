# Third-party notices

TeleSub uses the open-source components below. Each keeps its own license;
the full texts are in each package (`gem contents <name>`,
`frontend/node_modules/<name>/LICENSE`). Exact versions are pinned in
`Gemfile.lock` and `frontend/package-lock.json`. This inventory was taken for
1.0.0 from the lockfiles' metadata.

## Ruby gems (runtime)

| Component | License |
|---|---|
| Rails 8.1 and its frameworks, bcrypt, Pundit, Solid Queue, Solid Cache, Bootsnap and most transitive gems | MIT |
| Puma | BSD-3-Clause |
| pg | BSD-2-Clause |
| nio4r | MIT / BSD-2-Clause |
| msgpack, websocket-driver, websocket-extensions | Apache-2.0 |
| marcel | MIT / Apache-2.0 |
| Prawn, pdf-core, ttfunk | Ruby License, or GPL-2.0, or GPL-3.0 (TeleSub uses them under the Ruby License option) |
| prawn-table | Ruby License, or GPL-2.0, or GPL-3.0 |

Invoice PDFs use the standard PDF Helvetica font metrics bundled with Prawn
(Adobe AFM files, distributed with Prawn under Adobe's terms).

## Ruby gems (development and test only, not in the production image)

| Component | License |
|---|---|
| RuboCop and its plugins, SimpleCov, Minitest, debug | MIT |
| bundler-audit | GPL-3.0-or-later |
| Brakeman | Brakeman Public Use License |

## npm packages (frontend runtime)

| Component | License |
|---|---|
| Next.js, React, React DOM, MUI, Emotion and 100+ transitive packages | MIT |
| @swc/helpers | Apache-2.0 |
| hoist-non-react-statics, react-transition-group, source-map, source-map-js | BSD-3-Clause |
| yaml, picocolors, semver | ISC |
| tslib | 0BSD |
| caniuse-lite (browser data) | CC-BY-4.0 |
| sharp (optional image optimization in Next.js) | Apache-2.0 |
| @img/sharp-libvips-* (optional, prebuilt libvips) | LGPL-3.0-or-later |

Development-only npm tooling (TypeScript, ESLint, Vitest, Playwright,
openapi-typescript, Testing Library) is not part of the production image.
Most of it is MIT or Apache-2.0; the rest is ISC, BSD-2/3-Clause,
BlueOak-1.0.0, CC0-1.0, MIT-0, Python-2.0 (`argparse`) and MPL-2.0. The
MPL-2.0 packages include `axe-core` and `@axe-core/playwright`, used by the
accessibility checks of the end-to-end tests only.

## Container images

`ruby:3.4.13-slim` (Debian), `node:22-slim` (Debian), `postgres:17-alpine`
and, optionally, `axllent/mailpit`. Each image carries its distribution's
package licenses.
