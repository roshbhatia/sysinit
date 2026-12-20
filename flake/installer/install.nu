# Installs a prebuilt sysinit host from the installer image without network or evaluation.
def main [
    --host: string
    --disk: string
    --disko: path
    --system: path
    --user: string
] {
    if (^id -u | str trim) != "0" {
        error make {msg: "run as root: sudo sysinit-install"}
    }
    if not ($disk | path exists) {
        ^lsblk -d -o NAME,SIZE,MODEL,SERIAL
        error make {msg: $"($disk) not found; update hosts/($host)/disko.nix and rebuild the image"}
    }

    ^lsblk -o NAME,SIZE,TYPE,FSTYPE,LABEL,MOUNTPOINTS $disk
    print $"\nThis erases every partition on ($disk) and installs ($host)."
    let answer = input $"Type ($host) to continue: "
    if $answer != $host {
        error make {msg: "aborted; nothing was changed"}
    }

    ^$disko --yes-wipe-all-disks
    ^nixos-install --root /mnt --system $system --no-root-passwd --no-channel-copy

    print $"\nSet the login password for ($user)."
    ^nixos-enter --root /mnt -c $"passwd ($user)"

    print $"\nInstalled ($host). Remove the USB drive and run: reboot"
}
