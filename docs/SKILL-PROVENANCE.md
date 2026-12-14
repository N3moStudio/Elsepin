# Build 108 project-local skill provenance

These notes describe tools in the original repository. The app source snapshot excludes those workstation tools.

Reviewed the original sources and installed focused Markdown adaptations in `.agents/skills`. They use the repository's existing test, storage and build workflows. The adaptations omit optional helpers and plugin setup, blanket invocation instructions, and upstream example commands that do not belong in Elsepin diagnostics. No hooks, binaries, external services, or account settings are installed.

| Upstream | Pinned revision and reviewed guidance | Installed skill directories |
| --- | --- | --- |
| Dimillian/Skills | [05ba982bfeb0d77d3c97d4542b0ee15034d05f84](https://github.com/Dimillian/Skills/tree/05ba982bfeb0d77d3c97d4542b0ee15034d05f84). [Concurrency](https://github.com/Dimillian/Skills/tree/05ba982bfeb0d77d3c97d4542b0ee15034d05f84/swift-concurrency-expert), [SwiftUI performance](https://github.com/Dimillian/Skills/tree/05ba982bfeb0d77d3c97d4542b0ee15034d05f84/swiftui-performance-audit). | `swift-concurrency-expert`, `swiftui-performance-audit` |
| CharlesWiltgen/Axiom | [d77408d93570644e5dfe3a14e201f188767bcb26](https://github.com/CharlesWiltgen/Axiom/tree/d77408d93570644e5dfe3a14e201f188767bcb26). [Energy](https://github.com/CharlesWiltgen/Axiom/blob/d77408d93570644e5dfe3a14e201f188767bcb26/axiom-codex/skills/axiom-performance/skills/energy-ref.md), [MapKit diagnostics](https://github.com/CharlesWiltgen/Axiom/blob/d77408d93570644e5dfe3a14e201f188767bcb26/axiom-codex/skills/axiom-location/skills/mapkit-diag.md), [storage](https://github.com/CharlesWiltgen/Axiom/tree/d77408d93570644e5dfe3a14e201f188767bcb26/axiom-codex/skills/axiom-audit-storage), [UI testing](https://github.com/CharlesWiltgen/Axiom/blob/d77408d93570644e5dfe3a14e201f188767bcb26/axiom-codex/skills/axiom-testing/skills/ui-testing.md). | `axiom-energy-profiling`, `axiom-persistence-safety`, `axiom-ui-testing`. MapKit diagnostic guidance supports the SwiftUI performance skill. |
| obra/superpowers | [22f0b463e7a5e579904dd6211a520321035526f7](https://github.com/obra/superpowers/tree/22f0b463e7a5e579904dd6211a520321035526f7). [Systematic debugging](https://github.com/obra/superpowers/tree/22f0b463e7a5e579904dd6211a520321035526f7/skills/systematic-debugging), [verification](https://github.com/obra/superpowers/tree/22f0b463e7a5e579904dd6211a520321035526f7/skills/verification-before-completion). | `systematic-debugging`, `verification-before-completion` |

Keep using Elsepin's existing `code-simplifier`, `swiftui-view-refactor`, and `elsepin-mobile-tester` for the local conventions and the native workflow. Older energy notes refer to Axiom installed in that environment. The new project-local energy skill can be used from this checkout.

## MIT license

Copyright (c) 2026 Thomas Ricouard
Copyright (c) 2025 Charles Wiltgen
Copyright (c) 2025 Jesse Vincent

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
