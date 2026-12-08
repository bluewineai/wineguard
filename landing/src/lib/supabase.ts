import { apiFetch, MIDDLEWARE_URL } from "@/lib/api";

export { MIDDLEWARE_URL, apiFetch };

export async function dispatchRemoteCommand(params: {
  machineId: string;
  sessionId?: string;
  workspaceId?: string;
  commandType: "SYNC_POLICY" | "REVOKE_MACHINE";
  payload?: Record<string, unknown>;
}) {
  const res = await apiFetch("/v1/commands/dispatch", {
    method: "POST",
    body: JSON.stringify({
      machine_id: params.machineId,
      session_id: params.sessionId,
      workspace_id: params.workspaceId,
      command_type: params.commandType,
      payload: params.payload ?? {},
    }),
  });

  if (!res.ok) {
    throw new Error(`Dispatch failed (${res.status}): ${await res.text()}`);
  }
  return res.json();
}
