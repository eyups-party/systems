# Contributing

Keep configurations simple, explicit and maintainable.

- Prefer upstream NixOS modules and maintained packages.
- Use containers when a suitable native alternative is unavailable.
- Keep machine-specific settings under `machines/`.
- Avoid unnecessary abstractions and custom patches.
- Keep secrets out of the Nix store.
- Preserve existing persistent data and state versions.
- Validate changes locally with `just check` before submitting a pull request.

Changes should have a clear purpose and reduce, rather than increase, maintenance overhead.
