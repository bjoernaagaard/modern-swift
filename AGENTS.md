# Modern Swift

The review and port skills use the rules in `swift-best-practices`. Keep one definition of each rule.
The macOS CI job reads the Swift version from the opening sentences and compiles fenced Swift examples.
Keep those version statements in sync when the toolchain changes.

Validate the skill metadata on Linux with `printf '%s\n' skills/*/ | xargs -n1 uvx --from skills-ref==0.1.1 agentskills validate`.
