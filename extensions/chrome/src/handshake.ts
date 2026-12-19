type NativeSender = (
  host: string,
  message: { type: "ping" },
) => Promise<unknown>;

export async function checkConnection(send: NativeSender): Promise<boolean> {
  const reply = await send("local.ytiv.mac", { type: "ping" });
  return (
    typeof reply === "object" &&
    reply !== null &&
    "type" in reply &&
    reply.type === "pong" &&
    "client" in reply &&
    reply.client === "Ytiv"
  );
}
