import { browserFields, nativeHost } from "./platform.js";

type NativeSender = (
  host: string,
  message: { type: "ping"; browser?: "edge" },
) => Promise<unknown>;

export async function checkConnection(send: NativeSender): Promise<boolean> {
  const host = await nativeHost();
  if (!host) return false;
  const reply = await send(host, { type: "ping", ...browserFields() });
  return (
    typeof reply === "object" &&
    reply !== null &&
    "type" in reply &&
    reply.type === "pong" &&
    "client" in reply &&
    reply.client === "Ytiv"
  );
}
