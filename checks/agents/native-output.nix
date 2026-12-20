{ pkgs }:
import ../lib/native.nix { inherit pkgs; } {
  name = "native-output-contracts";
  inputs = [
    pkgs.bun
    pkgs.git
    pkgs.nodejs
    pkgs.flock
  ];
  files = {
    "claude.ts" = ../../modules/home/programs/llm/harnesses/claude/output-mod/hooks/register.ts;
    "opencode.ts" = ../../modules/home/programs/llm/harnesses/opencode/plugins/sysinit-output.ts;
    "native-output.test.js" = ./native-output.test.js;
  };
  commands = [
    [
      "bun"
      "test"
      "./native-output.test.js"
    ]
    [
      "nu"
      "--no-config-file"
      ./output-rewrite.nu
      ../../modules/home/programs/llm/runtime/output-rewrite/rewrite.nu
      ../fixtures/output-rewrite-tools.nu
    ]
    [
      "nu"
      "--no-config-file"
      ./agents.nu
      "${../../modules/home/programs/llm/runtime/agents}/launch.nu"
    ]
    [
      "nu"
      "--no-config-file"
      ./native-session-index.nu
      "${../../modules/home/programs/llm/runtime/agents}/launch.nu"
    ]
  ];
}
