export function isOpaqueId(value) {
  return (
    typeof value === 'string' &&
    value.length >= 1 &&
    value.length <= 128 &&
    !/[^A-Za-z0-9_-]/.test(value)
  );
}
