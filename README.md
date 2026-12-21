# FlowDrop

Direct, offline sharing of files, photos and text on a reachable local network (Wi-Fi, Ethernet or hotspot). No account or cloud relay.

## Preview v0.5.2

Get the Windows x64 installer and architecture-specific Android APKs from [Releases](https://github.com/Madhu020907/FLOWDROP/releases). See [GitHub Actions](https://github.com/Madhu020907/FLOWDROP/actions) for build status. Windows uses an unsigned installer, Android uses test signing. Choose arm64-v8a (most modern phones), armeabi-v7a (32-bit ARM), or x86_64 (x86 emulators). Download sizes are recorded by CI; installed size is larger.

1. Update both devices to v0.5.2 for the latest interface. Single-file transfers remain compatible with v0.3.0–v0.4.2; both devices must use v0.5.0 or newer for batches.
2. On the receiver, open Receive. Listening starts automatically and stops as soon as you leave the tab, including during active reception. Keep the app open.
3. On the sender, select files/photos or enter text. Nearby FlowDrop receivers are automatically discovered over local UDP broadcast/multicast.
4. Tap the receiver’s name to start the transfer immediately. Manual IP transfers still use the Send button. After ten seconds without a result, a highlighted manual connection link below the file lets you enter the receiver's displayed IPv4 address.
5. Compare the security code on both screens. If all groups match and you recognize the other device, approve on both. **No encryption key needs to be entered.**
6. The sender streams the encrypted file, and the receiver saves it in its chosen folder and returns an authenticated acknowledgement. A fresh secure session is negotiated for each transfer.

Allow local-network access if Android asks, and allow FlowDrop on a trusted private Windows network. TCP 53317 carries transfers and UDP 53318 carries discovery. Do not forward either port to the internet. Guest network isolation, VPNs, firewalls and broadcast restrictions may prevent discovery; use the manual IP option when the two devices are reachable.

## Branding

FlowDrop uses an original geometric two-arrow icon, generated locally by `packaging/brand_icons.py` for Windows and Android and drawn by `lib/brand_logo.dart` within the app. No third-party logo artwork is used.

## Drag and drop

On Windows, drag one or more files or photos from Explorer onto the file area in Send, or use Browse files. Repeated drops append to the selection (up to 128 files). Dropping only selects files; tap the receiver to begin the encrypted transfer. Android uses the multi-selection file picker.

## Settings and history

Settings is a main navigation tab alongside Send and Receive. A random friendly device name is generated once per installation. Edit it or generate a new name in Settings when not sending or receiving. Choose English, Mandarin, Hindi, Spanish, Arabic, French, Bengali, Portuguese, Indonesian, Urdu or Telugu interface labels (some technical messages and FAQs remain English). The first ten follow total native and second-language speaker counts in the 2026 Ethnologue ranking; Telugu is retained for existing users. Settings sections open on demand. Choose Automatic (system), Light, Dark or Black appearance; change the save folder, run a network check or search FAQs from the same Settings screen. Tap History, then tap a filename or Open file to view it with an installed app. The Details icon shows sender, size, date and location. Common document and media formats are opened directly; Windows locates other types in Explorer instead of launching them. Android grants temporary read-only access to the selected file only. Clear history removes records only, not received files. Transfer activity shows a scrollable five-file window, overall byte progress and an estimated remaining time on both sender and receiver. The estimate is based on observed throughput; expand Details for status and byte counts. Connection details are collapsed below. Preferences and history are local to the device.

## Security model

Discovery requests carry a fresh random challenge. Receivers respond only while listening and available, using the sender's UDP source address. Device names and IP addresses are not authenticated by discovery. There is no IP-range scanning.

The connection uses ephemeral X25519 key agreement, with both public keys, fresh nonces, and device names bound into a domain-separated HMAC-SHA-256 session derivation. An 80-bit comparison fingerprint is shown on both devices; **compare every group** before approving. This detects an active intermediary if the codes are properly compared. The sender and receiver exchange distinct authenticated confirmation proofs. The shared session secret/private keys are never transmitted.

The transport derives independent data and acknowledgement keys using fresh salts, encrypts and authenticates metadata and ordered 1 MiB chunks with AES-256-GCM and unique sequence-number nonces. The receiver rejects truncated or tampered frames, stages each file and publishes after all declared sizes and the encrypted stream have been verified. The acknowledgement is separately authenticated. Receiver approval is required and the session is single-use.

This uses application-layer encryption over LAN TCP, not HTTPS. Device names, addresses, timing and approximate transfer sizes remain visible. Do not trust a device based on its advertised name alone. The preview has not received an independent security audit; use trusted private networks and verify the full displayed code. Stored files use operating-system storage protections, not FlowDrop encryption.

## Build locally

Install Flutter with the Windows desktop or Android SDK toolchain, then:

```sh
python packaging/prepare.py windows
# or: python packaging/prepare.py android
cd buildapp
flutter pub get
flutter test
flutter run
```

The CI workflow includes the Android file-picker SDK compatibility patch, builds and tests both platforms and publishes compressed, architecture-specific APKs and a Windows installer after both jobs succeed.

## Project layout

- `lib/main.dart`: responsive Material UI, four appearance modes, tap-to-send, received history, connection details, settings and searchable FAQs
- `lib/open_received.dart`: native file opening with executable-type restrictions
- `lib/local_state.dart`: random device names, saved preferences and received-file history
- `lib/discovery.dart`: bounded UDP discovery and receiving announcements
- `lib/transfer.dart`: ephemeral key agreement, approval and bounded-memory encrypted transport
- `test/`: protocol, discovery, transfer and widget tests
- `packaging/`: platform setup, Android local-network permission bridge and Windows installer
- `flowdrop.py`: historical incompatible, unencrypted prototype; do not use for sensitive transfers

## Limitations and roadmap

Up to 128 files or one text message per transfer; the encrypted metadata header is bounded. The receiver must be listening, and broadcast/multicast discovery depends on actual network and firewall conditions. Android file picking may create a temporary file copy and receiving storage can be app-private. Folder transfers, resume, OS-level background transfer, iOS/macOS/Linux packages and physical device testing are future work. The application has not been independently security-audited or benchmarked at 100 GB.
