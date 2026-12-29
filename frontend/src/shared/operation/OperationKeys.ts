/**
 * Remembers the idempotency key of every operation whose outcome is not known.
 *
 * Submitting the same content again then continues that operation. Different content, or
 * the same content after an answer, is a new operation with a new key. The keys are kept
 * outside the components, so they survive moving to another page, but not a reload.
 */
export class OperationKeys {
  readonly #unanswered = new Map<string, string>()

  /** The key under which to send this content. */
  begin(operation: string, content: unknown): string {
    const id = identify(operation, content)
    const key = this.#unanswered.get(id) ?? generateKey()
    this.#unanswered.set(id, key)
    return key
  }

  /** The API answered, so the operation either happened or was refused. */
  settle(operation: string, content: unknown): void {
    this.#unanswered.delete(identify(operation, content))
  }
}

function identify(operation: string, content: unknown): string {
  return JSON.stringify([operation, content])
}

// `crypto.randomUUID` does not exist on pages served over plain HTTP.
function generateKey(): string {
  const bytes = crypto.getRandomValues(new Uint8Array(16))
  return Array.from(bytes, (byte) => byte.toString(16).padStart(2, '0')).join('')
}
