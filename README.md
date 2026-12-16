# FlowDrop

Local-network file sharing. Initial Python networking prototype, not the final cross-platform application.

## Run
On the receiving computer: `python flowdrop.py receive --directory downloads`

On the sending computer: `python flowdrop.py send RECEIVER_IP path/to/file`

Use Python 3.10+. Both devices must be on a reachable LAN. Allow TCP port 53317 on trusted private networks only. The receiver prints a random pairing token; enter it when prompted by the sender.

## Limitations
This prototype supports one file per connection, bounded-memory streaming and SHA-256 integrity checking. It is not encrypted; use only on a trusted isolated network with non-sensitive test files. Do not expose the port to the internet. Destination filesystem must support hard links.

## Roadmap
- Desktop and mobile UI
- Device discovery and network diagnostics
- Folder and text sharing
- Authenticated TLS and resumable transfers
- Cross-platform integration and large-file benchmarks
