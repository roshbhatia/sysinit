{ lib, pkgs }:
let
  fetchNpmPkg =
    {
      name,
      version,
      hash,
    }:
    let
      basename = lib.last (lib.splitString "/" name);
    in
    pkgs.fetchzip {
      url = "https://registry.npmjs.org/${name}/-/${basename}-${version}.tgz";
      inherit hash;
      passthru.npmName = name;
    };

  buildNpmPkg =
    {
      name,
      version,
      hash,
      npmDepsHash,
      lockFile,
    }:
    pkgs.buildNpmPackage {
      pname = name;
      inherit version npmDepsHash;
      passthru.npmName = name;
      src = fetchNpmPkg { inherit name version hash; };
      postPatch = ''
        cp ${lockFile} package-lock.json
      '';
      npmFlags = "--ignore-scripts";
      dontNpmBuild = true;
      installPhase = ''
        runHook preInstall
        cp -r . $out
        runHook postInstall
      '';
    };

  mkFetchedNpmPackage =
    name: version: hash:
    fetchNpmPkg {
      inherit name version hash;
    };

  mkBuiltNpmPackage =
    name: version: hash: npmDepsHash: lockFile:
    buildNpmPkg {
      inherit
        name
        version
        hash
        npmDepsHash
        lockFile
        ;
    };

  packages = {
    context =
      mkFetchedNpmPackage "pi-context" "2.3.0"
        "sha256-jhzTPMVHFoVQfXghRq1ap/8Z+iNoYyH2tnAzuO1Ev/g=";
    subagents =
      (mkBuiltNpmPackage "pi-subagents" "0.90.0" "sha256-oZs1RSGZOY/gOlvNYl+w3CRDrfu3A8dRJ74CZ1xZeyA="
        "sha256-n7Bcd+IwYcp/3q0I3F8pWQmfYEn5LDBhMw9mzR1CsGM="
        ./locks/pi-subagents.lock.json
      ).overrideAttrs
        {
          npmFlags = [
            "--ignore-scripts"
            "--legacy-peer-deps"
          ];
        };
    readlineSearch =
      mkFetchedNpmPackage "pi-readline-search" "0.1.0"
        "sha256-HxomHcIceZX68M0f0ZcRJSiqDzqCI0p+wcyq8CVL514=";
    threads =
      mkFetchedNpmPackage "pi-threads" "0.2.1"
        "sha256-MF++ANxMplxx0qydKoozrnNTFtb4HQ/0s923cGrsPyM=";
    librarian =
      mkFetchedNpmPackage "pi-librarian" "1.3.7"
        "sha256-Obn+DyQD1WCptZO5t0YgUOdpGULNYfPxUA7NeGT7GfQ=";
    askUser =
      mkFetchedNpmPackage "pi-ask-user" "0.17.2"
        "sha256-klpWruz50S62kC/GyHNoQgwnpBCgWJxJyzN4eRNxQiA=";
    subdirContext =
      mkFetchedNpmPackage "pi-subdir-context" "1.1.7"
        "sha256-nPHuANl4j5Ank2ccLUQFLxRIxTPJCLF3G73NpU8xHnI=";

    webAccess = pkgs.buildNpmPackage {
      pname = "pi-web-access";
      passthru.npmName = "pi-web-access";
      version = "0.49.0";
      src = fetchNpmPkg {
        name = "pi-web-access";
        version = "0.49.0";
        hash = "sha256-kIibPjEaN4KzjHGs1HNLmrEHKVML9ts5AE61ZiYrWnI=";
      };
      postPatch = ''
        cp ${./locks/pi-web-access.lock.json} package-lock.json
      '';
      npmDepsHash = "sha256-DBEhMAQ3no60QHkz8il/Jr1Z9CCUagYAfRNXqpG169U=";
      npmFlags = [
        "--ignore-scripts"
        "--legacy-peer-deps"
      ];
      dontNpmBuild = true;
      installPhase = ''
        runHook preInstall
        cp -r . $out
        runHook postInstall
      '';
    };

    btw = mkFetchedNpmPackage "pi-btw" "0.11.0" "sha256-q0eqktMbChWzVOXxz+Ry5holaP6n3chv64K0eV/vx1o=";

    piRetry =
      mkFetchedNpmPackage "@narumitw/pi-retry" "0.31.0"
        "sha256-ZsuEnt7D7chVVNqZmMkwglkbIVe67BbcVS9I3iaNuaI=";

    piVcc =
      mkFetchedNpmPackage "@monotykamary/pi-vcc" "0.8.19"
        "sha256-g7h20UEbEGW+wWGrieWTGBH/rhWxmYcqtDX2rz+1C0Q=";

    piPermissionSystem =
      (mkBuiltNpmPackage "@gotgenes/pi-permission-system" "42.2.1"
        "sha256-+cizwqZEKAxEO5ii5OPzNBCMeZW+c8MuTXRV2kzfy3I="
        "sha256-PtE3B+nRYN8idXFQ7VJLb6lhwHKJ91RpAH6hCfjwDqg="
        ./locks/pi-permission-system.lock.json
      ).overrideAttrs
        {
          npmFlags = [
            "--ignore-scripts"
            "--omit=dev"
          ];
        };

    openaiFast =
      mkFetchedNpmPackage "@benvargas/pi-openai-fast" "1.1.2"
        "sha256-aRywGZq0Ml7vtBFn8YoCNevmDZgJ2TRZpNwRwPtDWlE=";

    openaiVerbosity =
      mkFetchedNpmPackage "@benvargas/pi-openai-verbosity" "1.2.0"
        "sha256-S5bqq5L6rr08OQ3S8UMru8uagRmMhEWYs1Emwaa5r/o=";

    plannotator =
      mkBuiltNpmPackage "@plannotator/pi-extension" "0.29.46"
        "sha256-4Mi6IgmjYmxPi/F8AcZ+ICfEvxRz7YvoVFLX/NTT9TM="
        "sha256-7i7uJNliJhSSjQR7QETO8IlU2IbS/OBh1eRaZtkOFMg="
        ./locks/plannotator.lock.json;

    piReverseLast =
      mkBuiltNpmPackage "@firstpick/pi-extension-reverse-last" "0.2.4"
        "sha256-2dcNJ6ief4v2wcrK4DxbgIzHAFPJTTmyFmybO3z4n3Q="
        "sha256-EEsBqbKe4xJPRk9VRmdbQVdV0ImICG1ickt7bkXMAYE="
        ./locks/pi-reverse-last.lock.json;

    diff = pkgs.buildNpmPackage {
      pname = "pi-diff";
      passthru.npmName = "@heyhuynhgiabuu/pi-diff";
      version = "0.10.0";
      src = pkgs.fetchurl {
        url = "https://registry.npmjs.org/@heyhuynhgiabuu/pi-diff/-/pi-diff-0.10.0.tgz";
        hash = "sha256-iUzz9pVZDt5bkH4Gv2sc/U6JBGsE197gToJ5myXvtJE=";
      };
      postPatch = ''
        cp ${./locks/pi-diff.lock.json} package-lock.json
      '';
      npmDepsHash = "sha256-ih22Uqs4bgie/mjomBGZcqzCn6bmLourEg9NggnmcGg=";
      npmFlags = "--ignore-scripts";
      dontNpmBuild = true;
      installPhase = ''
        runHook preInstall
        cp -r . $out
        runHook postInstall
      '';
    };
  };
in
{
  inherit
    fetchNpmPkg
    buildNpmPkg
    mkFetchedNpmPackage
    mkBuiltNpmPackage
    packages
    ;
}
