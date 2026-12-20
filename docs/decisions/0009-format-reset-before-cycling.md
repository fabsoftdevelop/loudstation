# 0009: Reset the audio format before switching a screen off

Date: 2026-12-20. Status: proposed, to be tested on real stuck displays before release. Takes three ideas from n0tevii's fork (n0tevii/loudstation, 2026-11-22), rewritten; see the discoveries for 2026-12-20.

## Context

The fork reported that changing a Dell U4021QW's audio bit depth and back restored its sound without the 3 s blackout of a cycle. It wired this in as a separate C helper, chosen by the exact product name `DELL U4021QW`, which replaced the cycle for that monitor only. It also added a result for a fix that could not be checked, and a fallback to `IOMobileFramebufferShim` when no `AppleCLCD2` exists.

## Decisions

- **Every fix tries a format reset first, for any display.** `resetAudioFormat` (Core, `FormatReset.swift`) switches the stream to another format and back. It chooses another bit depth at the same sample rate and channel count, else the same bit depth at another common sample rate, else does nothing (`alternateFormat`, unit-tested). It is aimed at the device LoudStation already has, by its UID, not looked up again by name. Nothing is tied to a model.
- **The cycle remains the fallback, unchanged.** If the display is still silent after the reset, or the check cannot tell, `repair` goes on to cycle exactly as before. The reset only ever adds a chance to avoid the blackout; it costs one probe (about 10 s on a stuck display) when it does not help.
- **Swift, in Core, under the cycle lock,** not a separate helper binary: Core Audio is as easy to reach from Swift, the app bundle stays one executable, and the reset never overlaps a cycle or another reset in another LoudStation process. Interrupts are ignored during it, as during a cycle. The original format is always put back, even after a failed first change.
- **`loudstation reformat`** resets the format and checks, and never switches a screen off, so the reset can be tested on its own. `--no-reformat` makes `fix` and `relink` behave as before.
- **A fix that could not be checked afterwards is `unverified`**, not `stillStuck`: exit code 4 (could not check) instead of 1, the display shows Couldn't Check, and the policy neither counts it as a failure nor reuses the silence from before it. It still counts against the limit on fixes. Before, a check that could not run counted towards giving up on the display.
- **`IOMobileFramebufferShim` entries are read as well as `AppleCLCD2`,** not only when there is no `AppleCLCD2` at all, so a Mac with one panel of each kind finds both. A shim entry that repeats an `AppleCLCD2` panel exactly is dropped, so a Mac that lists both for one panel does not make it ambiguous.

## Not taken from the fork

- **The new menu bar colours** (monochrome when all is well, red for any silent display, yellow while checking). Orange for a display you do not use for sound tells it apart from your speakers, and yellow on every routine check would be alarming. A matter of taste, unrelated to the fix.
- **Strings outside `L()`** and the Help text that lost its explanations.

## Open

The test plan is [testing-format-reset.md](../testing-format-reset.md).

- Whether the reset works on any monitor besides the fork's, and how often. Until confirmed, the extra probe is a cost on every fix where the reset does not help. If it never helps here, it may become an option, or a rule per monitor learnt from its own record of fixes.
- The app still refuses to fix a display it cannot cycle (the only screen, mirrored, unidentified). The reset could serve those, but only once it is known to work, and with its own limit, since a refused cycle does not count against the current one.
- The Fix Now hint and confirmation still say the screen goes black, which may now not happen. They change when the reset is confirmed, with their translations.
