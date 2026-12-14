"""Package the generated PNG sizes in the standard macOS ICNS container."""
import struct
import sys
from pathlib import Path

source = Path(sys.argv[1])
entries = [
    (b'icp4', 'icon_16x16.png'),
    (b'icp5', 'icon_32x32.png'),
    (b'icp6', 'icon_32x32@2x.png'),
    (b'ic07', 'icon_128x128.png'),
    (b'ic08', 'icon_256x256.png'),
    (b'ic09', 'icon_512x512.png'),
    (b'ic10', 'icon_512x512@2x.png'),
]
chunks = []
for tag, filename in entries:
    data = (source / filename).read_bytes()
    chunks.append(tag + struct.pack('>I', len(data) + 8) + data)
payload = b''.join(chunks)
Path(sys.argv[2]).write_bytes(b'icns' + struct.pack('>I', len(payload) + 8) + payload)
