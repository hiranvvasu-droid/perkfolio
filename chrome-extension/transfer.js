export const relay = "https://perkfolio-chat.onrender.com";
const utf8 = new TextEncoder();

function decodeURL(value) {
  const raw = atob(value.replace(/-/g, "+").replace(/_/g, "/"));
  return Uint8Array.from(raw, char => char.charCodeAt(0));
}

function base64(bytes) {
  let raw = "";
  for (let i = 0; i < bytes.length; i += 0x4000) {
    raw += String.fromCharCode(...bytes.subarray(i, i + 0x4000));
  }
  return btoa(raw);
}

export function sessionFromCode(raw) {
  const [, id, token, key] = /^PF1\.([0-9a-f]{32})\.([A-Za-z0-9_-]{43})\.([A-Za-z0-9_-]{43})$/.exec(raw.trim()) ?? [];
  if (!id || decodeURL(key).length !== 32) {
    throw new Error("Paste the complete pairing code shown in Perkfolio on iPhone.");
  }
  return { id, token, key };
}

export async function sealBatch(session, batch) {
  const key = await crypto.subtle.importKey("raw", decodeURL(session.key), "AES-GCM", false, ["encrypt"]);
  const nonce = crypto.getRandomValues(new Uint8Array(12));
  const data = new Uint8Array(await crypto.subtle.encrypt(
    { name: "AES-GCM", iv: nonce, additionalData: utf8.encode(session.id) },
    key, utf8.encode(JSON.stringify(batch))
  ));
  const packet = new Uint8Array(nonce.length + data.length);
  packet.set(nonce);
  packet.set(data, nonce.length);
  const encoded = base64(packet);
  if (encoded.length > 512_000) throw new Error("This transfer is too large. Save the offer file to import it directly.");
  return { id: crypto.randomUUID().replace(/-/g, ""), data: encoded };
}
