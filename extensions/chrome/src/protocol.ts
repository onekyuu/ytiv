interface Header {
  v: 1;
  instance: string;
  revision: number;
}

interface WebsiteRules extends Header {
  type: "state";
  name: string;
  mode: "allow" | "block";
  domains: string[];
  pageHashes?: string[];
  endMs: number;
  grants: Record<string, number>;
}

export type Snapshot = WebsiteRules | (Header & { type: "clear" });

function record(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

export function domain(value: unknown): value is string {
  return (
    typeof value === "string" &&
    value.length <= 253 &&
    value.includes(".") &&
    value
      .split(".")
      .every((label) => /^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$/.test(label))
  );
}

function deadline(value: unknown): value is number {
  return (
    typeof value === "number" &&
    Number.isSafeInteger(value) &&
    value > 0 &&
    value <= 8.64e15
  );
}

export function validSnapshot(value: unknown): value is Snapshot {
  if (
    !record(value) ||
    value.v !== 1 ||
    typeof value.instance !== "string" ||
    !value.instance.trim() ||
    typeof value.revision !== "number" ||
    !Number.isSafeInteger(value.revision) ||
    value.revision < 0
  )
    return false;
  if (value.type === "clear") return value.pageHashes === undefined;
  return (
    value.type === "state" &&
    typeof value.name === "string" &&
    !!value.name.trim() &&
    (value.mode === "allow" || value.mode === "block") &&
    Array.isArray(value.domains) &&
    value.domains.every(domain) &&
    (value.pageHashes === undefined ||
      (value.mode === "allow" &&
        Array.isArray(value.pageHashes) &&
        value.pageHashes.every(
          (hash) => typeof hash === "string" && /^[0-9a-f]{64}$/.test(hash),
        ))) &&
    deadline(value.endMs) &&
    record(value.grants) &&
    Object.entries(value.grants).every(
      ([host, end]) => domain(host) && deadline(end),
    )
  );
}

// A new native port starts a new sequence. A clear also advances the watermark.
export function readSnapshot(
  message: unknown,
  previous?: Snapshot,
): Snapshot | null {
  if (!validSnapshot(message)) return null;
  if (
    previous &&
    (previous.instance !== message.instance ||
      previous.revision >= message.revision)
  ) {
    return null;
  }
  return message;
}
