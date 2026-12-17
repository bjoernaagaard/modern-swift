#!/usr/bin/env bash
set -e
export BLOCKS=.build/blocks

# The Swift version matches the one the skills and README describe
actual=$(swift --version 2>&1 | sed -n 's/.*Swift version \([0-9]*\.[0-9]*\).*/\1/p' | head -1)
echo "Swift $actual"
for doc in README.md skills/swift-best-practices/SKILL.md; do
  stated=$(sed -n 's/^The rules\( below\)\{0,1\} describe Swift \([0-9.]*\) .*/\2/p' "$doc")
  if [ "$stated" != "$actual" ]; then
    echo "::error file=$doc::describes Swift $stated, but the toolchain is Swift $actual"
    exit 1
  fi
done

# Each file in lints/check triggers the warning it expects
# Strip the color and hyperlink escapes that swift build adds to diagnostics.
output=$( (swift build --package-path lints; swift format lint --recursive lints/check) 2>&1 |
  perl -pe 's/\e\]8;;.*?\e\\//g; s/\e\[[0-9;]*m//g')
failed=0
for file in lints/check/*.swift; do
  rule=$(sed -n 's/^\/\/ Expect: .*\[\(.*\)\].*/\1/p' "$file")
  if ! grep -F "$(basename "$file")" <<<"$output" | grep -F "[$rule]" > /dev/null; then
    echo "::error file=$file::expected [$rule]"
    failed=1
  fi
done
test "$failed" -eq 0

# Extract every Swift block in the skills
mkdir -p "$BLOCKS"
for doc in $(git ls-files 'skills/*.md' ':!:skills/*/evals/*'); do
  awk -v prefix="$BLOCKS/$(echo "$doc" | tr / _)" \
    -v package=".github/examples/$(basename "$doc" .md)" '
    /^```swift/ { n++; on = 1; block = ""; next }
    /^```/ && on {
      on = 0
      if (block ~ /(^|\n)\/\/ Sources\//) {
        split(block, lines, "\n")
        for (i = 1; i < length(lines); i++) {
          if (lines[i] ~ /^\/\/ Sources\//) {
            blank = 0
            file = package "/" substr(lines[i], 4)
            system("mkdir -p \"$(dirname \"" file "\")\"")
          } else if (lines[i] == "") blank++
          else {
            for (; blank > 0; blank--) print "" > file
            print lines[i] > file
          }
        }
      } else printf "%s", block > (prefix "-" n ".swift")
      next
    }
    on { block = block $0 "\n" }' "$doc"
done
mkdir -p "$BLOCKS/diffs"
for doc in $(git ls-files 'skills/*.md' ':!:skills/*/evals/*' ':!:skills/*/assets/*'); do
  awk -v prefix="$BLOCKS/diffs/$(echo "$doc" | tr / _)" '
    /^```diff/ { n++; on = 1; file = prefix "-" n ".swift"; print "import Foundation" > file; next }
    /^```/ { on = 0 }
    on && /^[ +]/ { print substr($0, 2) > file }
    on && /^$/ { print "" > file }' "$doc"
done

# Build the package examples
for package in .github/examples/*/; do
  swift build --package-path "$package"
done

# Compile the blocks with the settings from lints/Package.swift
dev=$(xcode-select -p)
toolchain=$(dirname "$(dirname "$(xcrun -f swiftc)")")
failed=0
for block in "$BLOCKS"/*.swift "$BLOCKS"/diffs/*.swift; do
  mode=-parse-as-library
  grep -q '^let package' "$block" && mode=
  case "$block" in "$BLOCKS"/diffs/*) mode= ;; esac
  for isolation in nonisolated MainActor; do
    if ! xcrun swiftc -emit-sil -o /dev/null -swift-version 6 $mode \
      -default-isolation "$isolation" \
      -enable-upcoming-feature NonisolatedNonsendingByDefault \
      -enable-upcoming-feature InferIsolatedConformances \
      -enable-upcoming-feature ExistentialAny \
      -enable-upcoming-feature InternalImportsByDefault \
      -strict-memory-safety \
      -Werror ExistentialAny -Werror StrictMemorySafety -Werror DeprecatedDeclaration \
      -I "$toolchain/lib/swift/pm/ManifestAPI" -package-description-version 6.2 \
      -plugin-path "$toolchain/lib/swift/host/plugins/testing" \
      -F "$dev/Platforms/MacOSX.platform/Developer/Library/Frameworks" \
      -I "$dev/Platforms/MacOSX.platform/Developer/usr/lib" \
      "$block"; then
      echo "::error::$(basename "$block") does not compile with default isolation $isolation"
      failed=1
    fi
  done
done
test "$failed" -eq 0

# Format lint every block with lints/.swift-format
swift format lint --strict --configuration lints/.swift-format \
  "$BLOCKS"/*.swift "$BLOCKS"/diffs/*.swift .github/examples/*/Sources/*/*.swift
