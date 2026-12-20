# To do: test the format reset on a stuck display

For the `feature/format-reset` branch, before it is merged. Background: the discoveries for 2026-12-20 and decision 0009. Record each result in the discoveries, dated, in the same change as whatever it leads to.

## Set up

- [ ] On the Mac with the external monitors: `git fetch && git switch feature/format-reset && make`
- [ ] `ioreg -c IOMobileFramebufferShim -l | grep -c IOMFBUUID`: note whether this Mac lists any panel as a shim (0 means none).
- [ ] `build/loudstation list`: note each display's audio ID.

## Each time a display is stuck

Do this before anything switches the display off. Quit the menu bar app or turn off **Fix Monitor Speakers Automatically** first, or it may fix the display before you do.

- [ ] `build/loudstation status` shows the display as No Sound.
- [ ] `ioreg -rc DCPAVAudioDriver -l`: note its `_transferStartTimeStamp` and `TransferCount`.
- [ ] `build/loudstation reformat --uid <id>`, which only resets the format and checks; it never switches a screen off. Note the exit code (`echo $?`): 0 sound back, 1 still silent, 3 not reset, 4 could not check.
- [ ] Note the formats it used, from `~/Library/Logs/loudstation.log` (the line starting `Resetting the audio format`).
- [ ] `ioreg -rc DCPAVAudioDriver -l` again: did `_transferStartTimeStamp` change?
- [ ] Save the kernel log: `/usr/bin/log show --last 2m --predicate 'sender CONTAINS "DCP"' > ~/Desktop/reformat-$(date +%H%M).log`. Look for `StartLink`.
- [ ] If it is still silent, `build/loudstation fix --uid <id> --no-reformat` to get the sound back the old way (the screen goes black for about 3 s).

## Overall

- [ ] Repeat over several replugs: one success may be luck.
- [ ] Try more than one monitor model, and both DisplayPort and HDMI if you can.
- [ ] Try a full `build/loudstation fix` on a stuck display, which resets and then cycles if needed, and check the log shows both steps.
- [ ] Run the branch's menu bar app with automatic fixing for a day or two: are fixes faster, or 10 s slower, than before?
- [ ] Decide, and record in decision 0009: keep the reset first for every display, make it an option, or drop it.
- [ ] If kept: change the Fix Now hint and the confirmation (`submenu.hint_blackout`, `confirm.body`), which still say the screen goes black, in `Localization/*.json`, then `make strings`.
