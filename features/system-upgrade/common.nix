{ inputs, pkgs, ... }:

{
  services.comin = {
    # Only a completed, successful deployment can suppress a later request.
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
