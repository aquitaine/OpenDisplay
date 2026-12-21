# RFC 0001: Software volume for monitor audio

- Status: Proposed
- Author: Farzad Hashemi

## Motivation

Some HDMI/DisplayPort outputs do not expose adjustable system volume in macOS.
This opt-in feature applies local software gain, supports the volume keys and
uses the existing monitor volume controls. The selected monitor UID, opt-in and
volume are saved so they can be restored across launches. macOS 14.2 or newer
and System Audio Recording permission are required. Accessibility is needed for
media keys. No audio is saved or transmitted.

## Design and recovery

A private device-scoped Core Audio tap, aggregate device and IOProc render
stereo Float32 PCM to the physical monitor with gain from zero to unity. The
app excludes its own audio process. Unsupported formats and failed starts unwind
temporary resources. Gain remains bounded; callbacks avoid blocking and zero
invalid or retired output. The selected monitor and gain survive a route change.

With software volume disabled, audio routing is left to macOS. While enabled,
a disappearing monitor can fall back to built-in speakers if that preference
is selected. Only the saved monitor UID can be automatically selected on
reconnect, and only while the expected built-in route remains selected; another
chosen output is preserved. The polling timer and Core Audio / wake observers
are registered only while software volume is enabled, including restored opt-in;
disabling it unregisters them. Device identity can
be ambiguous, and localized built-in speaker names may prevent fallback.

Display recovery takes priority over audio: a logical disconnect silences the
managed callback before the display operation and schedules cleanup afterward.
Audio teardown failures do not veto or delay display operations. A confirmed
display reconnect schedules audio recovery independently of the display task.
Cleanup, monitor endpoint readiness, permission rejection, and a manual output
change can leave audio recovery paused; these conditions must not block display
recovery. Retiring a failed HAL session retains its handle for later cleanup.
Restoring an unprocessed audio path can return hardware output to full volume.

## Validation and open questions

The audio smoke suite tests PCM layouts, ramping, gain, invalid buffers, idle and
stale callbacks, saved-monitor-only routing, monitoring lifecycle and recovery. Hardware tests are still needed for
unplug/replug, logical disconnect/reconnect, sleep/wake, denied permissions,
playback during recovery, two simultaneous monitors and speaker fallback. The
user reports the feature works on their own setup. Earlier repeated audio on
one monitor persisted after app exit and stopped after a cable reset; its root
cause is not established and hardware validation remains necessary.

Please review the capture, route selection and recovery design before merging.
