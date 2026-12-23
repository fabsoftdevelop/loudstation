# 0009: Display identity and optional playback routing

Date: 2026-12-23. Status: proposed.

## Context

[Two identical USB-C displays](../discoveries/dcp-display-audio.md#2026-12-23--two-usb-c-displays-on-macos-2721)
had distinct audio outputs, but restoring one could silence the other. Identifying a
display and deciding where to play audio are separate problems.

## Decisions

- **Match by audio UID, not by name or list position.** Combine AppleCLCD2 and
  IOMobileFramebufferShim records. Only collapse a one-to-one match with the
  same vendor, model and known serial. Reject ambiguous
  matches rather than risk cycling the wrong display. Store aliases in local
  preferences and exclude them from diagnostic logs.
- **Keep routing opt-in and separate from screen repair.** A user may want working
  audio without blanking a screen. Before switching, require a silent output and a
  working alternative from the same check. Recheck the current selection so a
  slow probe does not override a newer choice. With routing enabled, only the
  active output is eligible for automatic repair; cycling an inactive pin could
  silence the replacement.
- **Try one rate change per manual selection.** When the chosen display is silent,
  switching between 44.1 and 48 kHz may restore it without cycling the screen.
  Verify playback with a fresh probe: a successful property write does not prove
  the clock advanced. The new rate persists. Never repeat the change on a timer,
  since that could repeatedly interrupt the other output.
