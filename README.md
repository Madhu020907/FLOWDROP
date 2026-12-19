# FlowDrop

Direct, offline sharing of files, photos and text over a reachable local network (Wi-Fi, Ethernet or hotspot). No account or cloud relay.

## Encrypted preview (v0.2.1)

New in this release: redesigned Send and Receive screens, a persistent light/dark theme, individual IP and pairing key copy controls, a searchable FAQ with categories, and a TCP reachability test. The encrypted transfer protocol has not changed.

Download the Windows x64 installer or Android APK from [Releases](https://github.com/Madhu020907/FLOWDROP/releases) when both build jobs finish. See [GitHub Actions](https://github.com/Madhu020907/FLOWDROP/actions) for build status. The Windows installer is unsigned and the Android preview uses test signing.

1. Install the preview on the two devices.
2. On the receiver, select Receive and Start receiving.
3. Share the displayed IPv4 address and full random pairing key privately with the sender.
4. On the sender, enter those details, choose a file or enter text, and send.
5. The receiver stores the file in its displayed save folder and sends an authenticated acknowledgement.
6. Stop and start receiving before each new transfer to generate a fresh key.

Keep both applications open. Use a trusted private LAN. Do not forward TCP port 53317 on a router.

## Security model

Each receive session creates a cryptographically random 256-bit one-time pairing secret. The sender uses a fresh 256-bit salt and HMAC-SHA-256 to derive independent data and acknowledgement keys. AES-256-GCM authenticates encrypted metadata and each ordered 1 MiB data chunk using a unique sequence-number nonce under the per-transfer key. The receiver rejects truncated, reordered or tampered frames; it saves to a temporary file and publishes only after receiving the declared size. The acknowledgement is separately authenticated. The pairing key is not sent over the network.

This is application-layer authenticated encryption, not HTTPS. IP addresses, timing and approximate sizes remain visible. Share the key over a trusted channel, never in public; anyone with the key can send a file. This preview has not received an independent security audit, and denial-of-service is not prevented. Files at rest use the operating system's storage protections, not FlowDrop encryption.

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

GitHub Actions builds an APK and a Windows installer and publishes the preview after both jobs succeed.

## Project layout

- `lib/main.dart`: Material UI, send/receive, progress, diagnostics and FAQs
- `lib/transfer.dart`: bounded-memory encrypted transport
- `test/transfer_test.dart`: encryption, tamper and local round-trip tests
- `packaging/`: platform runner preparation and Windows installer
- `flowdrop.py`: historical unencrypted prototype, incompatible with v0.2.1; do not use for sensitive transfers

## Limitations and roadmap

Manual IPv4 pairing only, one file or text message per transfer. Android file picking may use a temporary file copy and app-private receiving storage. Device discovery, folder transfers, resume, native iOS/macOS/Linux validation and large-file stress testing are future work. There is no enforced small-file limit in the protocol; the practical limit depends on OS storage and networking. Not yet tested with 100 GB files, or across physical Android/Windows devices.
