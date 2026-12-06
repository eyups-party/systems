# Contributing

Security, data integrity, and reliability take precedence over simplicity.

## Engineering principles

- **KISS:** Minimize complexity, not line count.
- **YAGNI:** Add features or infrastructure only when there is a concrete need.
- **Explicit-first:** Prefer clear, predictable configuration over implicit assumptions.
- **DRY:** Prefer small, readable duplication to an abstraction that adds complexity.
- **Native-first:** Start with upstream NixOS modules and maintained packages. Use containers only when no suitable native alternative exists.
- **Upstream-first:** Prefer upstream fixes and supported configuration to local patches and workarounds.
- **Default-first:** Keep upstream defaults when they meet the requirements; do not restate them.
- **Declarative-first:** Express desired state with NixOS options rather than imperative scripts wherever practical.
- **Separation of concerns:** Keep each service's configuration, persistence, and lifecycle in its own module.

## Repository structure

- Keep reusable service modules under `services/` and machine-specific settings under `machines/`. Import services explicitly from the machines that need them.
- Do not add automatic imports, a central port registry, custom service factories, or unnecessary helpers.

## Change checks

- Keep secrets out of the Nix store.
- Preserve existing persistent data and state versions.
- Run `just check` locally before submitting a pull request.

Changes should have a clear purpose and reduce, rather than increase, maintenance overhead.
