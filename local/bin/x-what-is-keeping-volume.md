# x-what-is-keeping-volume

List the processes and attached disk images that keep external volumes from
being ejected. macOS only.

## Usage

```bash
x-what-is-keeping-volume [--help]
```

Every mounted external volume is checked: USB disks, cards and disk images.
Network shares are not.

Without root, only your own processes are listed. Run it with `sudo` to include
system ones such as Spotlight and Time Machine. Attached disk images are listed
either way.

## Exit status

- `0` – nothing found
- `1` – a volume is in use
- `2` – bad usage, or not macOS

## Example

```bash
$ x-what-is-keeping-volume
/Volumes/USB Stick
  PID     USER             COMMAND                       OPEN  FIRST PATH
  777     alice            zsh                              1  /Volumes/USB Stick
  attached disk image: /Volumes/USB Stick/backup.sparsebundle (PID 51342)
    release it with: diskutil eject /dev/disk6
```

<!-- vim: set ft=markdown spell spelllang=en_us cc=80 : -->
