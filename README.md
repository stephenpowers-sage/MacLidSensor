# Lid Angle Sensor — Ruby Edition

A Ruby CLI tool that reads the MacBook lid angle sensor and plays responsive audio (creaking door or theremin tone) as you open/close the lid.

Inspired by Objective-C macOS app by [Sam Gold](https://samhenri.gold).

## What It Does

1. **Reads the lid angle** from the MacBook's built-in HID orientation sensor via IOKit FFI bindings.
2. **Calculates angular velocity** using multi-stage exponential smoothing and noise filtering.
3. **Plays audio** that responds to lid movement:
   - **Creak mode**: Loops a WAV file whose volume/rate maps to movement speed (slow = loud creak, fast = silence).
   - **Theremin mode**: Synthesises a sine wave whose frequency maps to lid angle and volume to velocity.

## How It Works (High Level)

```
┌──────────────┐   IOKit HID FFI   ┌──────────────────┐   AngleProcessor   ┌───────────────┐
│ MacBook Lid  │ ────────────────▶ │   HidSensor       │ ────────────────▶ │ Audio Engine  │
│ Angle Sensor │  raw angle (deg)  │ (reads HID report)│  smoothed angle + │ (Creak or     │
│ (HID device) │                   └──────────────────┘  angular velocity   │  Theremin)    │
└──────────────┘                                                            └───────────────┘
       ▲                                                                           │
       │                           ┌──────────────────┐                            │
       └───── VID=0x05AC ──────── │ CLI (60 Hz loop)  │ ◀──── terminal output ────┘
              PID=0x8104           └──────────────────┘
```

### Key Components

| Component             | File                                            | Responsibility                                         |
| --------------------- | ----------------------------------------------- | ------------------------------------------------------ |
| `HidSensor`           | `lib/lid_angle_sensor/hid_sensor.rb`            | IOKit FFI bindings; discovers and reads the HID sensor |
| `AngleProcessor`      | `lib/lid_angle_sensor/angle_processor.rb`       | Pure-logic velocity calculation with smoothing/decay   |
| `CreakAudioEngine`    | `lib/lid_angle_sensor/creak_audio_engine.rb`    | WAV playback via `afplay` with velocity-mapped gain    |
| `ThereminAudioEngine` | `lib/lid_angle_sensor/theremin_audio_engine.rb` | Sine wave synthesis → temp WAV → `afplay`              |
| `CLI`                 | `lib/lid_angle_sensor/cli.rb`                   | Terminal UI and main polling loop                      |

### Install

```bash
cd ruby/
bundle install
chmod +x bin/lid_angle_sensor
```

### Run

```bash
# Default (creak mode)
bundle exec ruby bin/lid_angle_sensor

# Theremin mode
bundle exec ruby bin/lid_angle_sensor --mode theremin

# Custom WAV file for creak mode
bundle exec ruby bin/lid_angle_sensor --wav /path/to/CREAK_LOOP.wav

# Debug logging
LID_ANGLE_LOG_LEVEL=DEBUG bundle exec ruby bin/lid_angle_sensor
```

### Run Tests

```bash
cd ruby/
bundle exec rspec
```

## Permissions Required on macOS

| Permission                        | Why                                                            | How to Grant                                                                                            |
| --------------------------------- | -------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------- |
| **IOKit HID access**              | Reading the lid angle sensor requires direct HID device access | The app must run **outside the App Sandbox**. No special entitlements needed for unsigned local builds. |
| **Microphone / Input Monitoring** | Not required                                                   | —                                                                                                       |
| **Accessibility**                 | Not required                                                   | —                                                                                                       |
| **Full Disk Access**              | Not required                                                   | —                                                                                                       |

If distributing the app:

- **Unsigned binaries** will be blocked by Gatekeeper. Use `xattr -d com.apple.quarantine <binary>` or sign the app.
- **Notarisation** is recommended for distribution but not required for local use.

## Known Limitations

### Sensor Access

- The sensor is identified by hard-coded Apple VID/PID (`0x05AC`/`0x8104`). This is an **undocumented, reverse-engineered** interface that may break on future hardware.
- **M1 MacBook Air / Pro** users have reported the sensor is not detectable.
- Running inside the macOS App Sandbox will fail — IOKit HID requires unsandboxed access.

### Audio Quality

- **Creak mode** uses `afplay` for playback, which does not support real-time volume/rate ramping. The original Obj-C version uses AVAudioEngine with smooth gain curves — the Ruby version approximates this with start/stop toggling.
- **Theremin mode** writes short WAV buffers to temp files and plays them sequentially. This produces audible stepping rather than the smooth continuous tone of the original. Ruby's GVL prevents reliable sample-level real-time synthesis.
- For production-quality audio, a native C extension using AudioToolbox/CoreAudio would be necessary.

### Platform

- macOS only. The `HidSensor` will raise `PlatformError` on non-Darwin platforms.
- `afplay` is a macOS-specific command-line audio player.

### Versus the Original Obj-C App

- No GUI (uses terminal output instead of Cocoa window).
- Audio fidelity is lower due to `afplay` limitations.
- The `AngleProcessor` logic is an exact algorithmic port and produces identical results given the same inputs and timing.

## Architecture Decisions

1. **`AngleProcessor` is pure logic** — no I/O, no FFI, no time dependency (accepts injectable time source). This makes the core DSP fully deterministic and testable.
2. **`HidSensor` wraps all unsafe FFI** — isolates platform-specific code and validates all returned data.
3. **Audio engines are swappable** — the CLI instantiates whichever engine the user selects; both share the same `update` interface pattern.
4. **Shell commands are escaped** — all paths passed to `afplay` go through `Shellwords.escape` even though they originate from our own code.

## License

MIT — see [LICENSE](../LICENSE).
