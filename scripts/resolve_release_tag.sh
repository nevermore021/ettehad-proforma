#!/usr/bin/env bash
# Resolve the release version/build from app/pubspec.yaml and the release tag.
#
# Called by .github/workflows/release.yml. Behaviour:
#   * workflow_dispatch: the manual `tag` input wins. GITHUB_REF_NAME is the
#     branch name on dispatch and must never be used as a tag. An empty tag
#     input is a dry-run (the documented input contract).
#   * tag push: GITHUB_REF_NAME is the pushed tag (the workflow only triggers
#     for tags matching v*).
#   * Publishing (dry_run=false) requires TAG == "v$VERSION" so a release tag
#     can never silently disagree with app/pubspec.yaml.
#
# Inputs (env): EVENT_NAME, INPUT_TAG, INPUT_DRY_RUN, GITHUB_REF_NAME,
#               GITHUB_OUTPUT, optional PUBSPEC.
# Outputs (to $GITHUB_OUTPUT): version, build, tag, dry_run.
set -euo pipefail

PUBSPEC="${PUBSPEC:-app/pubspec.yaml}"
OUT="${GITHUB_OUTPUT:-/dev/null}"

if [ ! -f "$PUBSPEC" ]; then
  echo "::error::Cannot find $PUBSPEC; refusing to continue." >&2
  exit 1
fi
LINE=$(grep '^version:' "$PUBSPEC" | head -n 1 | sed 's/version: *//' | tr -d '\r')
if [ -z "$LINE" ] || [ "${LINE#*+}" = "$LINE" ]; then
  echo "::error::Could not parse version from $PUBSPEC (expected 'version: X.Y.Z+N')." >&2
  exit 1
fi
VERSION=${LINE%%+*}
BUILD=${LINE##*+}

EVENT_NAME="${EVENT_NAME:-}"
INPUT_TAG="${INPUT_TAG:-}"
INPUT_DRY_RUN="${INPUT_DRY_RUN:-}"
GITHUB_REF_NAME="${GITHUB_REF_NAME:-}"

if [ "$EVENT_NAME" = "workflow_dispatch" ]; then
  # The manually supplied tag wins; never fall back to the branch name.
  TAG="$INPUT_TAG"
  if [ -n "$TAG" ]; then
    DRY_RUN="${INPUT_DRY_RUN:-false}"
  else
    # Documented input contract: an empty tag means dry-run only.
    DRY_RUN=true
  fi
else
  # Tag push: the pushed tag is the release tag.
  TAG="$GITHUB_REF_NAME"
  DRY_RUN=false
  if [ -z "$TAG" ]; then
    echo "::error::Cannot resolve the release tag from ref '${GITHUB_REF:-}'; refusing to continue." >&2
    exit 1
  fi
fi

if [ "$DRY_RUN" != "true" ] && [ "$TAG" != "v$VERSION" ]; then
  echo "::error::Release tag '$TAG' does not match app/pubspec.yaml version 'v$VERSION'; refusing to publish." >&2
  exit 1
fi

{
  echo "version=$VERSION"
  echo "build=$BUILD"
  echo "tag=$TAG"
  echo "dry_run=$DRY_RUN"
} >> "$OUT"
echo "Resolved version=$VERSION build=$BUILD tag=$TAG dry_run=$DRY_RUN"
