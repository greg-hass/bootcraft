# ULTRATHINK_AUDIT.md

ULTRATHINK AUDIT

Read and strictly follow `ULTRATHINK_PROTOCOL.md`.

## Objective
Perform a **full-project audit** of a Swift iOS/macOS codebase and produce an **evidence-based, prioritized** improvement plan.

## Scope
Entire repository: all targets, modules, packages, tests, scripts, CI configs, and assets.

## Output
Create a markdown file named:

`ULTRATHINK_AUDIT_RESULTS.md`

---

## REQUIRED OUTPUT FORMAT

### 1. Folder & Module Structure
- Current structure map
- Module boundaries and dependency analysis
- Structural violations
- Proposed target structure

### 2. Workflow & CI/CD Gaps
- Current pipeline
- Bottlenecks and gaps
- Missing safeguards
- Recommended minimum and ideal CI

### 3. Redundant / Dead Code
- Dead files and code
- Duplicate utilities
- Unused assets and localizations

### 4. Performance Hotspots
- CPU, memory, UI-thread risks
- SwiftUI and concurrency pitfalls
- Instrumentation plan

### 5. Maintainability & Scalability
- Coding standards
- Testability
- Architecture risks

### 6. Recommendations & Refactor Plan
- Top actions by ROI
- Phased execution plan
- Do-not-do list

---

## REQUIRED TABLES

### Findings
| ID | Area | Priority | Effort | Impact | Evidence | Fix |

### Dependency Issues
| From | To | Type | Problem | Fix |

### Test Gaps
| Area | Coverage | Risk | Proposed Tests |
