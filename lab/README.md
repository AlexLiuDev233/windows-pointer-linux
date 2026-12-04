# Windows/Linux pointer lab

These tools manage research VMs and historical captures. The old Hyprland
end-to-end harness is no longer supported. For the current desktop adapter,
see [KWin setup](../kwin/README.md).

```sh
lab/pointer-lab.sh start
lab/pointer-lab.sh status
lab/pointer-lab.sh screenshot windows
lab/pointer-lab.sh stop
```

## initial provisioning

Check the Debian host:

```sh
python3 lab/preflight.py
```

The dependencies are ordinary Debian packages except for the Windows ISO
itself. The preflight checks KVM, libvirt/QEMU, configfs HID support, MinGW,
WinRM support, VNC automation, capture tools, RAM, and disk space.

Provision the Linux guest from the verified Debian cloud image:

```sh
lab/vm-lab.sh provision-linux
lab/vm-lab.sh wait-linux
```

Provision the Windows guest from a genuine Windows 11 ISO:

```sh
lab/vm-lab.sh provision-windows /absolute/path/to/windows-11.iso
lab/vm-lab.sh wait-windows
```

After provisioning, use only the everyday `pointer-lab.sh` commands.

## Bluetooth hardware tests

Real Bluetooth is optional and intentionally separate from pointer-algorithm
conformance.

```sh
sudo lab/bluetooth-radio.sh status
sudo lab/bluetooth-radio.sh attach-windows
sudo lab/bluetooth-radio.sh attach-linux
sudo lab/bluetooth-radio.sh detach
```

This path passes through **one dedicated USB Bluetooth adapter**, not a PCI
USB controller. It refuses any adapter carrying a connected host device. On
the current host, the built-in AX210 is marked `HOST-IN-USE` because it carries
the Pebble, so an additional USB Bluetooth dongle is required.

A dedicated dongle preserves the host keyboard, mouse, webcam, and built-in
Bluetooth. It covers the guest Bluetooth/HID stack and real radio transport.
It does not claim to test the guest against the motherboard's physical xHCI
driver; that distinction is not relevant to pointer acceleration and is not
worth taking over every host USB device.

Physical sensor movement cannot be automated without a mechanical actuator.
When nobody is present, run only the synthetic conformance test.

## unsafe research-only path

`lab/unsafe/full-xhci-controller.sh` is retained only to reproduce low-level
controller experiments. It refuses attachment unless an explicit expert
override is provided because it disconnects every device on the motherboard
controller. It is never called by preflight, `start`, `test`, `status`, or
`stop`.
