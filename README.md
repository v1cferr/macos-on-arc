# macos-kvm-lab

macOS 26 Tahoe (the last Intel release) under QEMU/KVM via
[OSX-KVM](https://github.com/kholia/OSX-KVM), for studying the macOS UX.
Personal use only; no Apple binaries are committed.

- `bin/setup`: clone OSX-KVM, fetch the Tahoe recovery, create the disk in `state/`.
- `bin/macos-kvm`: boot the VM (6 vCPUs, 6 GB RAM pinned on fault when `ulimit -l` is unlimited, SSH on host port 10022, `SSH_PORT` to change).

`state/` has CoW disabled (`chattr +C`) because the home is btrfs.
- `bin/snapshot save NAME | restore NAME | list`: internal qcow2 snapshots, VM off.

## Updates

Only Tahoe 26.x point releases: macOS 27 dropped Intel, so it cannot run here. Before each
Software Update: shut down, `bin/snapshot save pre-26.x`, boot, update. If it breaks,
`bin/snapshot restore pre-26.x`.
