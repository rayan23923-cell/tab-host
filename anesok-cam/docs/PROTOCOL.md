# ANESOK-401 WiFi camera — protocol notes

Reverse-engineered on 2026-09-19 from the vendor app (`com.i4season.ypc_endscop` 1.0.112, SDK
"Tieniu" = `libWifiCamera.so`) running on an Honor ELN-L09, plus live experiments from this
project's lab app. Everything marked **CONFIRMED** was seen on the wire or in a camera reply.
Everything marked **DECODED** comes from the ARM64 disassembly only. **OPEN** = unknown.

## Device
| Item | Value | Source |
|---|---|---|
| Model / firmware | `TX806-XRH-401`, `V24` | reply to cmd 0x01 (CONFIRMED) |
| SSID | `ANESOK-401-12e5` (open network) | Android |
| Camera IP / MAC | `192.168.1.1` / `d8:83:32:95:e0:50` | ARP + reply (CONFIRMED) |
| Tablet IP | `192.168.1.10` | DHCP |

The `e0 50` seen in every heartbeat and video header is the **last two bytes of the MAC**, not a port.

## Endpoints on the camera (all UDP)
| Port | Purpose | Status |
|---|---|---|
| 10005 | general commands: 0x01 check-online, 0x0F notify-port, 0x1A set-time | CONFIRMED (acks) |
| 10006 | stream commands: 0x15, 0x16. **Also the source port of video datagrams** | CONFIRMED |
| 6080 / 6090 | receive the 8-byte keep-alives `23 36 00 00 00 00 36 99` and `66 00 01 00 00 00 01 99`, sent by the vendor app at least every 3 s; hard-coded constants | DECODED + seen in pcap |
| TCP 80, 10005 | **closed** ("Connection refused" from the camera itself). The SYN-ACKs in the PCAPdroid capture came from PCAPdroid's local stack | CONFIRMED |

Camera -> tablet: heartbeat every ~1 s from camera port 51225 to **tablet UDP 10007**.

## Command frame (client -> camera) — DECODED, replies CONFIRMED
```
[0..3]  ee ff ee ff        magic (0xFFEEFFEE little-endian)
[4..5]  u16 LE             counter, +1 per command; reply echoes it
[6..7]  u16 LE             command id
[8..9]  01 00              (reply: 01 02  -> byte 9 = 0x02 is the "response" flag)
[10..11] u16 LE            payload length
[12..]  payload
```
Reply = same header with `[9]=0x02` and the payload echoed. The vendor checks magic + counter (+ cmd).

| id | payload | port | meaning | status |
|---|---|---|---|---|
| 0x01 | none | 10005 | check-online; **reply is 140 B device info** (model, fw, SSID, MAC) | CONFIRMED |
| 0x1A | year u16, month, day, hour, min, sec | 10005 | set camera clock | acked |
| 0x0F | u32 (6789 = vendor's TCP notify port) | 10005 | set notify port | acked |
| **0x04** | video port u16 LE, audio port u16 LE (0 = none), tablet IPv4 (network order) = 8 B | 10006 | **START VIDEO**: camera replies (12 B) and streams to that port at once | **CONFIRMED, this is the one** |
| 0x15 | `02 00 01` | 10006 | unknown (sent once at vendor start-up) | acked, not needed for video |
| 0x16 | u16 LE local port | 10006 | "open video (force)" | acked, **does not move the stream** |

Commands from any source port are acked (the camera echoes any well-formed header), so an ack does not prove the command did anything: only 0x04 changes where video goes.

The old 29-byte `EE FF EE FF … 0x61/0x62/0x11` layout that the previous widget used is a mirror of the
camera's *heartbeat*, not the command format. Heartbeat: `ee ff ee ff ctr16 09 00 00 00 11 00 02 c9 01 00 00 00 00 <mac[4..5]> 00…` (29 B).

**Do not fuzz opcodes.** The SDK also exposes `format`, `reset`, `updateFirmware`, `setlic`,
`cameraWifiConfSet` (SSID/password). Only send commands whose meaning is known.

## Video (camera:10006 -> stream owner's UDP port) — CONFIRMED
```
[0]    01            type = video
[1]    u8            packet counter (wraps at 256)
[2]    u8            frame number (+1 per frame)
[3]    01 on last packet of the frame, else 00
[4..5] u16 LE        packets in this frame (last packet only)
[6..9] 08 00 00 00
[10..15] <mac[4..5]> 80 02 e0 01     (NOT the image size)
[16..]  <=1400 B of one complete baseline JPEG (FFD8..FFD9, DRI 80, AVI1 marker)
```
1280x720, ~24 fps, ~33 KB/frame, ~1.1 MB/s, ~7% of frames lose a datagram (drop them).
Implemented and tested in `lib/protocol/wire.dart` (140 frames from a real 5 MB capture, 0 corrupt).

## Starting the stream — SOLVED (2026-09-19 12:21)
One datagram is enough, from the socket that will receive the video:
```
to 192.168.1.1:10006   ee ff ee ff 01 00 04 00 01 00 08 00 <port lo> <port hi> 00 00 c0 a8 01 0a
reply (12 B)           ee ff ee ff 01 00 04 00 01 00 00 00      -> video starts arriving on <port>
```
Found by disassembling `cameraRecordStatusSync` in libWifiCamera (the 0x04 builder reads the same
global that holds the video socket's port). Verified: works while the camera is already streaming to
another app (it takes over), on a cold start, after backgrounding the app, and the stream then runs
indefinitely with **no keep-alive, no heartbeat replies and no other command** (checked 40 s+, 30 fps).
Not needed: 0x01, 0x0F, 0x15, 0x16, 0x1A, the 8-byte 6080/6090 packets, heartbeat acks.
Untested: zeros instead of the tablet IP; audio (audio port field); stopping the stream; LED/brightness
and other settings (opcodes unknown); what the camera does if two clients start it.
`CameraClient` (lib/protocol/camera_client.dart) re-sends the command whenever video stops for 3 s.

## Light (LED) — CONFIRMED on hardware (2026-09-19 13:00)
Command 0x0A to UDP 10005, payload 3 bytes. Read `[ch, 0, 0]`; write `[0x10|ch, on, level]`. The reply payload is
`[ch, on, level]`. The camera's light is channel 1, level 0-100 (`01 01 64` = on, 100). Tested: set 30 -> read
back 30 -> restored 100; on/off toggled from the app and verified by read-back. `CameraControl` (camera_control.dart).
Channels 0 and 2 read `00 00`. Getters for exposure (0x10) and image parameters (0x12) return an empty ack on this
model, i.e. unsupported. Command 0x0E (5-byte payload u8,u16,u16) is the stream/resolution config, NOT Wi-Fi credentials.

## Not found: Wi-Fi name / password change
No command for it exists in libWifiCamera.so's send sites (24 sites decoded), the vendor app's Settings page has only
language/account/privacy/about/help, and the SDK's `cameraWifiConfSet` is the 0x0E stream config. `cameraHttpApi::getssid`
belongs to another camera family (HTTP to 192.168.1.254). The Java layer (classes.dex) has not been decompiled (no
jadx here); `cameraCmd` (0x0C, 6-byte payload) is a generic wrapper whose codes are defined in Java. Do not guess writes.

## Physical button on the camera — CONFIRMED (2026-09-19 13:23, verified 13:31)
The heartbeat (29 B, camera -> tablet UDP 10007, ~1/s) carries a **press counter in byte 17**:
`ee ff ee ff <ctr16> 09 00 00 00 11 00 02 c9 01 00 00 <PRESS> 00 <mac[4..5]> 00...`. It goes 00,01,02,... with each
press and the camera sends the heartbeat immediately (0.5 s apart in the capture), so latency is well under a second.
`CameraButtonWatcher` (lib/protocol/button_watcher.dart): first heartbeat = baseline, an increase of 1..16 (mod 256) =
press(es), a bigger jump = camera restarted. Live screen saves a snapshot on each press: 5 presses -> 5 valid JPEGs.
Only ONE socket may listen on :10007 (two would split the datagrams), so the events screen reads from the watcher.
Untested: other/long presses (a long press switches the camera to USB mode according to the user).

## All six camera keys (2026-09-20) — zoom in CONFIRMED, others from the vendor code
The heartbeat carries SIX 4-bit press counters (not one 8-bit counter). libWifiCamera's `cameraRecordStatusSync` (0x31148)
compares them with the previous heartbeat (delta 1..9 = presses, wraps at 16) and logs
`picbutton, videobutton, zoomup, zoomdown, frozen, mirror`. Byte offsets are packet indexes (packet[12] = type byte):
| key | byte | nibble |
|---|---|---|
| photo | 17 | low |
| video | 17 | high |
| zoom in | 18 | high |
| zoom out | 18 | low |
| freeze | 21 | low |
| mirror | 21 | high |
The mapping comes from the log-string addresses used next to each counter (`button-pic`, `button-videonum`, `button-zoomupnum`,
`button-zoomdownnum`, `button-frozennum`, `button-mirrornum`). Verified on the real camera with the lab app: byte 18 was 0x60,
the user pressed zoom in 3 times -> 0x90 (byte 17 unchanged). Photo was verified earlier (5 presses -> 5 photos).
NOT yet pressed on hardware: zoom out, video, freeze, mirror. Consequence for old code: reading byte 17 as one counter
would treat a video press (+0x10) as a photo press; `CameraButtonWatcher` now decodes nibbles and emits `keyEvents`.
Zoom is digital (the camera streams fixed 1280x720 frames), done in the app: `CameraZoomController` (x1.25 per press, 1x..5x).

## Battery — percentage CONFIRMED by code + vendor UI, charging flag OPEN (2026-09-19)
The heartbeat's type byte is packet[12] (1, 2 or 3; the camera sends type 2). For type 2 the u16 LE at packet[13..14]
is a bit field decoded from libWifiCamera's handler (0x31148): **bits 1-7 = battery percent**. The real camera sends
`c9 01` = 0x01C9 -> (0x01C9 >> 1) & 0x7F = 100, matching the full-battery icon in the vendor app. Bits 0 and 8 are
flags (both 1 now); which one means "charging" is unknown until the charger is plugged/unplugged while watching the
field (Settings -> Camera events logs every change). `CameraStatus.fromHeartbeat`, shown by `BatteryChip`.
packet[18] became 0x90 after a long button press earlier that day; probably "last key event", not battery.

## Performance notes
Steady state on the test tablet: ~30 fps (the camera's own rate), 0 datagrams dropped by the kernel over 15 s. The kernel
counter RcvbufErrors (`/proc/net/snmp`) had reached 27721 since boot: datagrams are lost when the isolate stalls and the
default 208 KB socket buffer (~6 frames) overflows, which looks like stutter. Mitigations: SO_RCVBUF 4 MB
(`CameraClient`, rmem_max is 16 MB), `LiveFrameView` (only the image widget rebuilds; latest-frame-wins decoding).
The clinic app that was installed was a DEBUG build; release is much faster to start (~8 s vs ~30 s to the login screen).

## USB mode / Wi-Fi name and password
The user says the camera's PC app changes SSID/password over USB, and that the camera only appears on the PC after
pressing a button continuously. Not investigated yet: no PC app on this machine, camera never enumerated
(watched 9 min for a new USB device, none). Needs: camera plugged in + long-press, then read VID/PID/class.

## Method notes
* PCAPdroid (VPN) **breaks** this camera: it needs fixed local ports and replies come to them. Use it only
  to see what the vendor sends while searching.
* Best oracle without root: `/proc/net/dev` wlan0 rx delta (is the camera streaming?), `/proc/net/udp` filtered by the
  vendor app's uid (its sockets), and binding a whole port range in the lab (`bindrange`) to see where video lands.
* Lab scripts: `adb shell "run-as com.clinic.anesok_cam sh -c 'cat > files/script.txt'" < script.txt`, then press Start.
* Disassembly: NDK `llvm-objdump -d libWifiCamera.so`; interesting functions: `new_all_Info_init`,
  `openVideoForceApi`, `cameraCheckOnline`, `new_send_data_new2`, helper at 0x307bc (send+wait reply).

## Safety incident (2026-09-19 12:06)
After ~40 experimental packets (incl. set-time twice and heartbeat spoofing) the camera stopped answering ARP/ping and
stopped streaming; a power-cycle fixed it. Cause unproven. Since then only known-meaning commands were sent.
