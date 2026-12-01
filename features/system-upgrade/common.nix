{ inputs, pkgs, ... }:

{
  services.comin = {
    # Comin 0.14.0 can mistake a revert for a duplicate of the penultimate deployment.
    package = inputs.comin.packages.${pkgs.stdenv.hostPlatform.system}.comin.overrideAttrs (old: {
      patches = (old.patches or [ ]) ++ [ ./comin-last-completed-deployment.patch ];
    });
    exporter.listen_address = "127.0.0.1";
    retention = {
      deployment_boot_entry_capacity = 5;
      deployment_successful_capacity = 5;
      deployment_any_capacity = 10;
    };
  };
}
