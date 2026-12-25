// Tells a group's other members that someone is at the store, or that it's last call.
// The app calls this after saving the change. Does nothing until the APNS_* secrets are
// set (see the README).

type Phone = {
  token: string;
  bundle_id: string;
  is_sandbox: boolean;
  group_name: string;
  shopper_name: string;
};

const messages: Record<string, (phone: Phone) => { title: string; body: string }> = {
  trip_started: (phone) => ({
    title: `🛒 ${phone.shopper_name} is at the store`,
    body: `Need anything? Add it to ${phone.group_name} now.`,
  }),
  last_call: (phone) => ({
    title: `🔔 Last call from ${phone.shopper_name}!`,
    body: `Five minutes left to add to ${phone.group_name}.`,
  }),
};

const base64url = (data: Uint8Array | string) =>
  btoa(typeof data === "string" ? data : String.fromCharCode(...data))
    .replaceAll("+", "-").replaceAll("/", "_").replaceAll("=", "");

async function appleToken(key: string, keyId: string, teamId: string) {
  const der = Uint8Array.from(
    atob(key.replace(/-----[^-]+-----|\\n|\s/g, "")),
    (character) => character.charCodeAt(0),
  );
  const algorithm = { name: "ECDSA", namedCurve: "P-256", hash: "SHA-256" };
  const signingKey = await crypto.subtle.importKey("pkcs8", der, algorithm, false, ["sign"]);
  const unsigned = [
    { alg: "ES256", kid: keyId },
    { iss: teamId, iat: Math.floor(Date.now() / 1000) },
  ].map((part) => base64url(JSON.stringify(part))).join(".");
  const signature = await crypto.subtle.sign(algorithm, signingKey, new TextEncoder().encode(unsigned));
  return `${unsigned}.${base64url(new Uint8Array(signature))}`;
}

/** Calls this project's own API with full access. */
function admin(path: string, init: RequestInit = {}) {
  const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  return fetch(`${Deno.env.get("SUPABASE_URL")}${path}`, {
    ...init,
    headers: { apikey: key, Authorization: `Bearer ${key}`, "Content-Type": "application/json", ...init.headers },
  });
}

Deno.serve(async (request) => {
  const key = Deno.env.get("APNS_KEY");
  const keyId = Deno.env.get("APNS_KEY_ID");
  const teamId = Deno.env.get("APNS_TEAM_ID");
  if (!key || !keyId || !teamId) {
    return Response.json({ sent: 0, reason: "Push notifications aren't set up." });
  }

  const { group_id: groupId, kind } = await request.json().catch(() => ({}));
  if (typeof groupId !== "string" || !Object.hasOwn(messages, kind)) {
    return Response.json({ error: "Expected group_id and kind." }, { status: 400 });
  }

  // Ask Auth who sent this, using the token they sent.
  const caller = await admin("/auth/v1/user", {
    headers: { Authorization: request.headers.get("Authorization") ?? "" },
  });
  const { id: userId } = await caller.json().catch(() => ({}));
  if (!caller.ok || !userId) {
    return Response.json({ error: "You need to be signed in." }, { status: 401 });
  }

  const claim = await admin("/rest/v1/rpc/claim_announcement", {
    method: "POST",
    body: JSON.stringify({ target_group: groupId, caller: userId, announcement: kind }),
  });
  if (!claim.ok) {
    console.error("claim_announcement failed", claim.status, await claim.text());
    return Response.json({ error: "Couldn't look up who to notify." }, { status: 500 });
  }
  const phones: Phone[] = await claim.json();
  if (phones.length === 0) return Response.json({ sent: 0 });

  const authorization = `bearer ${await appleToken(key, keyId, teamId)}`;
  const results = await Promise.all(phones.map(async (phone) => {
    // APNS_HOST is only set by the tests.
    const host = Deno.env.get("APNS_HOST") ??
      `https://api.${phone.is_sandbox ? "sandbox." : ""}push.apple.com`;
    try {
      const response = await fetch(`${host}/3/device/${phone.token}`, {
        method: "POST",
        headers: {
          authorization,
          "apns-topic": phone.bundle_id,
          "apns-push-type": "alert",
          "apns-priority": "10",
          // Not worth delivering once the moment has passed.
          "apns-expiration": String(Math.floor(Date.now() / 1000) + (kind === "last_call" ? 300 : 1800)),
          "apns-collapse-id": groupId,
        },
        body: JSON.stringify({
          aps: { alert: messages[kind](phone), sound: "default", "interruption-level": "active" },
          group_id: groupId,
        }),
      });
      if (response.ok) return true;
      const { reason } = await response.json().catch(() => ({ reason: "unknown" }));
      console.error("Apple refused a notification", response.status, reason);
      if (response.status === 410 || reason === "BadDeviceToken") {
        // The app was deleted from that phone.
        await admin(`/rest/v1/devices?token=eq.${phone.token}`, { method: "DELETE" });
      }
    } catch (failure) {
      console.error("Couldn't reach Apple", failure);
    }
    return false;
  }));
  return Response.json({ sent: results.filter(Boolean).length });
});
