def main [config: path] {
    let acl = '(rw,sync,root_squash,no_subtree_check,mountpoint)'
    let clients = [arrakis.local urth.local $env.CONTROLLER] | each {|host| $host + $acl } | str join ' '
    open --raw $config | str replace '@CONTROLLER@' $env.CONTROLLER | save --force /run/homelab/k0s.yaml
    [94.140.14.14 94.140.15.15 $env.ROUTER 100.100.100.100 'fd7a:115c:a1e0::53'] | each {|ip| $"nameserver ($ip)\n" } | str join | save --force /run/homelab/kubelet-resolv.conf
    $"/storage/services ($clients)\n" | save --force /run/homelab/homelab-services.exports
}
