import { workflow, z } from "scaffold";

const input = z.object({
  session: z.string().min(1),
  host: z.string().min(1),
  runner: z.string().min(1),
  check: z.array(z.string()).min(1),
});

export default workflow(
  "verify-session",
  input,
  async (run, { session, host, runner, check }) => {
    const revision = await run.json("session-revision", {
      agentRef: session,
      argv: ["agents", "review", session, "--json"],
      field: "revision",
      output: z.string().regex(/^(?:[0-9a-f]{40}|[0-9a-f]{64})$/),
    });
    // Check the guest HEAD and invoke the argv in the same Ere workspace.
    const verify = [
      "actual=$(git rev-parse --verify HEAD) || exit 1",
      'if [ "$actual" != "$1" ]; then echo "Expected $1, found $actual" >&2; exit 1; fi',
      "shift",
      'exec "$@"',
    ].join("\n");
    const result = await run.exec("runner-check", {
      agentRef: session,
      argv: [
        "ere",
        "--host",
        host,
        "exec",
        runner,
        "--",
        "sh",
        "-c",
        verify,
        "verify-session",
        revision,
        ...check,
      ],
    });
    if (result.exitCode !== 0)
      throw Error(
        "Runner check exited with " +
          result.exitCode +
          ". See runner-check logs.",
      );
    return {
      session,
      host,
      runner,
      revision,
      check,
      exitCode: result.exitCode,
    };
  },
);
