# Telemachus Wire Protocol

Status: implementation documentation for the current development branch. This
is not yet a stable compatibility promise.

Telemachus carries one full-duplex byte stream over TCP. USB mode reaches the
Mac listener through `adb reverse`; wireless mode connects directly over the
LAN. TCP preserves byte order but not application-message boundaries, so every
length-prefixed message must be parsed incrementally.

## Connection admission

Loopback connections are treated as USB and do not perform application-layer
authentication. This relies on ADB authorization and on the listener's
loopback admission rules.

Non-loopback connections require wireless mode and a 32-byte bearer token. The
client begins with:

```text
"SSWA" (4 bytes) | token (32 bytes) | name length (1 byte) | UTF-8 name (1..64 bytes)
```

The server responds:

```text
"SSWR" (4 bytes) | status (1 byte)
```

Status values are `0` success, `1` invalid token, `2` invalid magic, and `3`
invalid device name. A successful client may then send capability messages.
The authentication exchange is not encrypted or replay-resistant.

Pairing QR codes use:

```text
telemachus://HOST:PORT?t=BASE64URL_32_BYTE_TOKEN&name=URL_ENCODED_NAME
```

Anyone who obtains that URI has the wireless credential until it is reset.

## Message types

The first byte is the message type:

| Type | Direction | Meaning |
| ---: | --- | --- |
| 0 | Mac to Android | Legacy video frame |
| 1 | Mac to Android | Display configuration |
| 2 | Android to Mac | Touch event |
| 3 | Mac to Android | Server shutdown |
| 4 | Android to Mac | Ping |
| 5 | Mac to Android | Pong |
| 6 | Mac to Android | Video frame with capture metadata |
| 7 | Android to Mac | Keyframe request |
| 8 | Android to Mac | Client supports frame metadata |
| 9 | Android to Mac | Client has no HEVC decoder |
| 10 | Mac to Android | Selected codec |
| 11 | Android to Mac | Client device info |
| 12 | Both directions | Device-info capability |
| 13 | Both directions | Tablet brightness capability (no payload) |
| 14 | Both directions | Android system brightness (one unsigned byte) |

Types 8 and 9 are opt-in capability messages. A client that supports frame
metadata sends type 9 (when it has no HEVC decoder) BEFORE type 8, because
the host finalizes protocol startup as soon as it sees type 8. The host must
not send type 10 unless the client sent type 9, because older clients
disconnect on unknown server messages.

Type 12 is a single-byte device-info capability offer: the client sends type
12, the host answers with type 12, and only then does the client send the
66-byte type 11 payload (64-byte null-padded UTF-8 model name + 1-byte max
refresh rate in Hz). A client must NOT reconnect after receiving type 3
(server shutdown); it closes without attempting to reconnect.

Byte order is split by direction: fixed-width fields in host-to-client
messages (displayConfig width/height/rotation, and the frame length +
metadata timestamp) are big-endian/network order, while client-to-host
touch and ping payloads are little-endian. Refer to the codec
implementations and tests for the exact current field layout. Any protocol
change must add a cross-platform fixture test and describe old/new
mixed-version behavior here.

## Tablet brightness

Android offers type 13 only after connecting over loopback USB or completing
wireless authentication, and only with **Modify system settings** access.
The Mac accepts with type 13. Only then does Android restore the last verified
level saved on that tablet, if any, and report its current level. Older Macs
ignore the single offer byte, so there is no restore or report. Older Android
and Linux clients never offer it and receive neither new message.

Type 14 carries a percentage from 1 to 100. The Mac waits for the first
report before sending a request. Android checks permission on every write,
reads the setting back, and replies with the actual percentage. A report of
zero means access is unavailable: hide the slider until reconnection. Zero
is never a command. The Mac keeps only the latest slider position while a
write is outstanding. Disconnect discards this state without changing Android
brightness or Adaptive Brightness mode.

Example (decimal bytes): Android `[13]`, Mac `[13]`, Android `[14, 27]`, Mac
`[14, 51]`, Android `[14, 51]`. If permission is then revoked, a Mac request
`[14, 82]` receives `[14, 0]` and leaves the saved 51% intact.

## Backpressure and recovery

The host keeps at most one frame in the network send and one safe successor.
When preserving inter-frame dependencies is no longer possible, it drops the
backlog and requests a new sync frame. Clients may request a keyframe after
decoder loss or stale output.

## Compatibility policy

New client-to-host payload-free capability bytes are preferable when old hosts
can safely ignore them. New host-to-client messages must be negotiated first.
Unbounded lengths, platform-native integer layouts, and implicit TCP packet
boundaries are prohibited.
