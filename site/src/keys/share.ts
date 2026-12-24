/** A config packed into the part of a link after `#`, which browsers never send to a server */

const PREFIX = '#c=';
const MAX_BYTES = 100_000;

async function pipe(bytes: Uint8Array<ArrayBuffer>, through: ReadableWritablePair<Uint8Array, BufferSource>, limit = Infinity): Promise<Uint8Array<ArrayBuffer>> {
  const reader = new Blob([bytes]).stream().pipeThrough(through).getReader();
  const chunks: Uint8Array<ArrayBuffer>[] = [];
  let length = 0;
  for (;;) {
    const { done, value } = await reader.read();
    if (done) break;
    length += value.length;
    if (length > limit) {
      await reader.cancel();
      throw new Error('This link holds more than a config.');
    }
    chunks.push(new Uint8Array(value));
  }
  return new Uint8Array(await new Blob(chunks).arrayBuffer());
}

export async function packConfig(toml: string): Promise<string> {
  const packed = await pipe(new TextEncoder().encode(toml), new CompressionStream('deflate-raw'));
  const text = Array.from(packed, (b) => String.fromCharCode(b)).join('');
  return PREFIX + btoa(text).replaceAll('+', '-').replaceAll('/', '_').replace(/=+$/, '');
}

/** Null when the link holds no config. Throws when it holds a broken one */
export async function unpackConfig(hash: string): Promise<string | null> {
  if (!hash.startsWith(PREFIX)) return null;
  const text = atob(hash.slice(PREFIX.length).replaceAll('-', '+').replaceAll('_', '/'));
  const bytes = Uint8Array.from(text, (c) => c.charCodeAt(0));
  return new TextDecoder().decode(await pipe(bytes, new DecompressionStream('deflate-raw'), MAX_BYTES));
}
