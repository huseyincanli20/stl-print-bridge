/**
 * STL Print Bridge — Cloudflare R2 Sıfır-Egress 3D Dosya Köprüsü (Worker)
 *
 * Uç Noktalar (Endpoints):
 *  - GET    /health                     -> Bağlantı kontrolü
 *  - PUT    /upload/<visibility>/<key>  -> Supabase JWT doğrulamalı .stl / .3mf yükleme
 *  - POST   /sign-url                   -> Gizli (private) modeller için 15 dk geçerli imzalı Slicer linki üretir
 *  - GET    /files/<visibility>/<key>   -> Global CDN üzerinden .stl / .3mf indirme (CORS açık)
 *  - DELETE /files/<visibility>/<key>   -> Yalnızca dosya sahibinin silebildiği R2 silme uç noktası
 */

const CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, HEAD, PUT, POST, DELETE, OPTIONS",
  "Access-Control-Allow-Headers": "Content-Type, Authorization, X-Content-Type",
  "Access-Control-Expose-Headers": "Content-Length, ETag",
};

export default {
  async fetch(request, env) {
    if (request.method === "OPTIONS") {
      return new Response(null, { status: 204, headers: CORS_HEADERS });
    }

    const url = new URL(request.url);
    const path = url.pathname;

    if (request.method === "GET" && path === "/health") {
      return jsonResponse({ ok: true, storage: "Cloudflare R2", zeroEgress: true });
    }

    // 1. Upload .stl or .3mf to R2 (Requires valid Supabase User JWT)
    if (request.method === "PUT" && path.startsWith("/upload/")) {
      const user = await verifySupabaseUser(request, env);
      if (!user) {
        return jsonResponse({ error: "Yetkisiz erişim: Geçerli Supabase oturumu gerekli." }, 401);
      }

      const rawKey = decodeURIComponent(path.slice("/upload/".length));
      // Enforce user namespace: public/<userId>/... or private/<userId>/...
      const expectedPrefixPublic = `public/${user.id}/`;
      const expectedPrefixPrivate = `private/${user.id}/`;
      if (!rawKey.startsWith(expectedPrefixPublic) && !rawKey.startsWith(expectedPrefixPrivate)) {
        return jsonResponse({ error: "Dosya anahtarı kullanıcı klasörüyle eşleşmiyor." }, 403);
      }

      const contentType =
        request.headers.get("Content-Type") ||
        (rawKey.toLowerCase().endsWith(".3mf") ? "model/3mf" : "model/stl");

      await env.STL_BUCKET.put(rawKey, request.body, {
        httpMetadata: {
          contentType,
          cacheControl: rawKey.startsWith("public/")
            ? "public, max-age=31536000, immutable"
            : "private, max-age=300",
        },
        customMetadata: {
          ownerId: user.id,
        },
      });

      const fileUrl = `${url.origin}/files/${rawKey}`;
      return jsonResponse({ ok: true, key: rawKey, url: fileUrl });
    }

    // 2. Generate 15-minute signed HTTPS URL so desktop slicers can pull private models safely
    if (request.method === "POST" && path === "/sign-url") {
      const user = await verifySupabaseUser(request, env);
      if (!user) {
        return jsonResponse({ error: "Yetkisiz erişim" }, 401);
      }

      const body = await request.json();
      const key = body.key || "";
      if (!key.startsWith(`private/${user.id}/`) && !key.startsWith("public/")) {
        return jsonResponse({ error: "Bu dosya için imza yetkiniz yok." }, 403);
      }

      const expiresAt = Math.floor(Date.now() / 1000) + 900; // 15 minutes
      const sig = await hmacSign(`${key}:${expiresAt}`, env.SIGNING_SECRET);
      const signedUrl = `${url.origin}/files/${key}?exp=${expiresAt}&sig=${sig}`;
      return jsonResponse({ ok: true, signedUrl, expiresAt });
    }

    // 3. Download / Stream .stl or .3mf from R2
    if ((request.method === "GET" || request.method === "HEAD") && path.startsWith("/files/")) {
      const key = decodeURIComponent(path.slice("/files/".length));

      // Private models require either valid short-lived HMAC signature OR owner Bearer token
      if (key.startsWith("private/")) {
        const exp = Number(url.searchParams.get("exp") || "0");
        const sig = url.searchParams.get("sig") || "";
        let authorized = false;

        if (exp > Math.floor(Date.now() / 1000) && sig) {
          const expectedSig = await hmacSign(`${key}:${exp}`, env.SIGNING_SECRET);
          authorized = sig === expectedSig;
        }
        if (!authorized) {
          const user = await verifySupabaseUser(request, env);
          if (user && key.startsWith(`private/${user.id}/`)) {
            authorized = true;
          }
        }
        if (!authorized) {
          return jsonResponse({ error: "Özel arşiv dosyası: İmza süresi dolmuş veya yetkisiz." }, 403);
        }
      }

      const object = await env.STL_BUCKET.get(key);
      if (!object) {
        return jsonResponse({ error: "Model dosyası R2 üzerinde bulunamadı." }, 404);
      }

      const fileName = key.split("/").pop() || "model.stl";
      const headers = new Headers(CORS_HEADERS);
      object.writeHttpMetadata(headers);
      headers.set("ETag", object.httpEtag);
      headers.set("Content-Disposition", `inline; filename="${fileName}"`);

      return new Response(request.method === "HEAD" ? null : object.body, {
        status: 200,
        headers,
      });
    }

    // 4. Delete object from R2 (Owner only)
    if (request.method === "DELETE" && path.startsWith("/files/")) {
      const user = await verifySupabaseUser(request, env);
      if (!user) {
        return jsonResponse({ error: "Yetkisiz erişim" }, 401);
      }
      const key = decodeURIComponent(path.slice("/files/".length));
      if (!key.startsWith(`public/${user.id}/`) && !key.startsWith(`private/${user.id}/`)) {
        return jsonResponse({ error: "Yalnızca kendi yüklediğiniz dosyaları silebilirsiniz." }, 403);
      }
      await env.STL_BUCKET.delete(key);
      return jsonResponse({ ok: true });
    }

    return jsonResponse({ error: "Bulunamadı" }, 404);
  },
};

async function verifySupabaseUser(request, env) {
  const auth = request.headers.get("Authorization") || "";
  if (!auth.startsWith("Bearer ")) return null;
  try {
    const resp = await fetch(`${env.SUPABASE_URL}/auth/v1/user`, {
      headers: {
        Authorization: auth,
        apikey: env.SUPABASE_ANON_KEY,
      },
    });
    if (!resp.ok) return null;
    return await resp.json();
  } catch (_) {
    return null;
  }
}

async function hmacSign(payload, secret) {
  const enc = new TextEncoder();
  const cryptoKey = await crypto.subtle.importKey(
    "raw",
    enc.encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"]
  );
  const sigBuf = await crypto.subtle.sign("HMAC", cryptoKey, enc.encode(payload));
  return [...new Uint8Array(sigBuf)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

function jsonResponse(data, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: {
      ...CORS_HEADERS,
      "Content-Type": "application/json; charset=utf-8",
    },
  });
}
