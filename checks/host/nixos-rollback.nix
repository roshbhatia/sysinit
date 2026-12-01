{ pkgs, inputs }:

pkgs.testers.runNixOSTest {
  name = "sysinit-nixos-rollback";

  node.specialArgs = { inherit inputs; };

  nodes.machine =
    { config, lib, ... }:
    {
      imports = [ ../../features/system-upgrade/nixos.nix ];

      services.comin.enable = lib.mkForce false;
      virtualisation.writableStore = true;

      environment.etc."rollback-probe".text = lib.mkDefault "baseline";
      specialisation.candidate.configuration.environment.etc."rollback-probe".text = "candidate";

      systemd.services.rollback-probe = {
        wantedBy = [ "multi-user.target" ];
        restartTriggers = [ config.environment.etc."rollback-probe".source ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
        };
        script = "install -m 0644 /etc/rollback-probe /run/rollback-probe";
        path = [ pkgs.coreutils ];
      };
    };

  testScript = ''
    machine.start()
    machine.wait_for_unit("rollback-probe.service")

    profile = "/nix/var/nix/profiles/system"
    current = "/run/current-system"
    booted = "/run/booted-system"
    baseline = machine.succeed(f"readlink -f {booted}").strip()
    candidate = machine.succeed(f"readlink -f {baseline}/specialisation/candidate").strip()

    def set_system(path: str) -> None:
        machine.succeed(f"nix-env --profile {profile} --set {path}")

    def verify_system(path: str, marker: str) -> None:
        machine.wait_for_unit("rollback-probe.service")
        machine.succeed(
            f"test \"$(readlink -f {current})\" = {path}",
            f"grep -Fx {marker} /run/rollback-probe",
        )

    verify_system(baseline, "baseline")
    set_system(baseline)
    baseline_generation = machine.succeed(f"readlink {profile}").strip()

    # Put the booted closure under retention pressure before switching to the candidate.
    disposable_generations = []
    for number in range(6):
        disposable = machine.succeed(
            f"printf '%s' {number} >/tmp/gc-fixture; nix-store --add /tmp/gc-fixture"
        ).strip()
        set_system(disposable)
        disposable_generations.append(machine.succeed(f"readlink {profile}").strip())

    set_system(candidate)
    machine.succeed(f"{candidate}/bin/switch-to-configuration test")
    verify_system(candidate, "candidate")
    machine.succeed("systemctl start nix-gc.service")
    machine.succeed(
        f"test ! -L {profile.rsplit('/', 1)[0]}/{disposable_generations[0]}",
        f"test \"$(readlink -f {booted})\" = {baseline}",
        f"test -x {baseline}/bin/switch-to-configuration",
        f"test \"$(readlink -f {profile})\" = {candidate}",
    )

    generation = baseline_generation.removeprefix("system-").removesuffix("-link")
    machine.succeed(
        f"nix-env --profile {profile} --switch-generation {generation}",
        f"{profile}/bin/switch-to-configuration test",
    )
    verify_system(baseline, "baseline")
  '';
}
