import { createHash } from 'node:crypto';

// Optional for legacy clients. New offline writers must send both fields.
export function mutation(body, action) {
  const { baseVersion, mutationId } = body ?? {};
  if (baseVersion === undefined && mutationId === undefined) return null;
  if (!Number.isSafeInteger(baseVersion) || baseVersion < 1 ||
      baseVersion >= Number.MAX_SAFE_INTEGER ||
      typeof mutationId !== 'string' || !/^[A-Za-z0-9_-]{1,64}$/.test(mutationId)) {
    return false;
  }
  const hash = createHash('sha256')
    .update(JSON.stringify([action, body.data ?? null]))
    .digest('hex');
  return { baseVersion, mutationId, hash };
}
export function mutationFields(value) {
  return value ? { lastMutationId: value.mutationId, lastMutationHash: value.hash } : {};
}
export function isReplay(current, value) {
  return value && current?.version === value.baseVersion + 1 &&
    current.lastMutationId === value.mutationId && current.lastMutationHash === value.hash;
}
