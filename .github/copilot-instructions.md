# Code review

Review changes for clear functional regressions or risks that affect users. Prefer actionable findings backed by the changed code.

- Check that stale lyrics requests cannot replace the currently playing track. Preserve cancellation, request spacing, and the distinction between an unavailable server and missing lyrics.
- Keep AppKit panels manager-owned and keep the menu bar entry point available. Do not assume a build confirms UI behavior.
- Flag changes that broaden permissions, transmit more playback metadata, or log sensitive data.
- Distinguish offline checks from playback, permissions, or first-launch behavior that requires macOS testing.
- Do not treat a Copilot review as a merge approval. Leave unrelated formatting and style changes out of the review.
