{ pkgs }:
let
  name = "ere-arrakis-codex";
  uuid = "a3a4ad3a-5199-450d-a198-c18e90c866e6";
  port = 22043;
  diskDirectory = "/var/lib/ere/codex";
in
{
  inherit
    name
    uuid
    port
    diskDirectory
    ;
  domain = pkgs.writeText "${name}.xml" ''
    <domain type='kvm' xmlns:qemu='http://libvirt.org/schemas/domain/qemu/1.0'>
      <name>${name}</name>
      <uuid>${uuid}</uuid>
      <memory unit='MiB'>4096</memory>
      <vcpu>2</vcpu>
      <os>
        <type arch='x86_64' machine='pc'>hvm</type>
        <boot dev='hd'/>
      </os>
      <features><acpi/><apic/></features>
      <devices>
        <disk type='file' device='disk'>
          <driver name='qemu' type='qcow2'/>
          <source file='${diskDirectory}/workspace.qcow2'/>
          <target dev='vda' bus='virtio'/>
        </disk>
        <disk type='file' device='cdrom'>
          <driver name='qemu' type='raw'/>
          <source file='${diskDirectory}/seed.iso'/>
          <target dev='hda' bus='ide'/>
          <readonly/>
        </disk>
        <serial type='pty'><target port='0'/></serial>
        <console type='pty'><target type='serial' port='0'/></console>
        <channel type='unix'><target type='virtio' name='org.qemu.guest_agent.0'/></channel>
      </devices>
      <qemu:commandline>
        <qemu:arg value='-netdev'/>
        <qemu:arg value='user,id=ere,hostfwd=tcp:127.0.0.1:${toString port}-:22'/>
        <qemu:arg value='-device'/>
        <qemu:arg value='virtio-net-pci,netdev=ere,addr=0x10'/>
      </qemu:commandline>
    </domain>
  '';
}
