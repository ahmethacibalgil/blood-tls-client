# AGENTS.md — Setup and Usage Guide for AI Coding Agents

Use this file when installing, configuring, or writing Blood code against `ahmethacibalgil/blood-tls-client` (`v0.1.0`).

## 1. Prerequisites
- Blood compiler `v0.0.23` (`blood --version`).
- Host OS for live FFI: macOS (`arm64` / `x86_64`) or Linux (`x86_64` / `arm64`).
- Note: Blood is pre-alpha; keep `toolchain: "0.0.23"` in `workspace.blood` (or `package.blood` when not in a workspace).

## 2. Package Layout
This repository exports two packages:
- `tls_client` (`path: "core"`): **pure Blood, zero FFI, verdict-cache enabled, Wasm-safe**. Holds types, profiles, codecs, `Transport` service, `Transport.Fixed` mock layer, and `linear struct Session`.
- `tls_client.native` (`path: "native"`): **thin FFI wrapper** around `bogdanfinn/tls-client` v1.18.1 (`libtls-client`). Requires `allow_ffi: true`.

## 3. Install the Native Library (Required for Live Requests Only)
Download and run `native/fetch_or_build.sh` from the repository:

```sh
# macOS (downloads v1.18.1, verifies SHA-256, patches @rpath install_name, ad-hoc signs, links to /opt/homebrew/lib or /usr/local/lib)
curl -fsSLO https://raw.githubusercontent.com/ahmethacibalgil/blood-tls-client/v0.1.0/native/fetch_or_build.sh
chmod +x fetch_or_build.sh
./fetch_or_build.sh --install
```

On **Linux**, Blood rejects `$ORIGIN` in manifest `ld_flags`. After `./fetch_or_build.sh`:
```sh
sudo install -m 0755 libtls-client.so /usr/local/lib/libtls-client.so && sudo ldconfig
```
(Or set `LD_LIBRARY_PATH` to the directory containing `libtls-client.so` at runtime.)

To compile from Go source instead of using the prebuilt release (requires `go` and a C compiler):
```sh
./fetch_or_build.sh build --install
```

## 4. Add Dependencies to the User's Project

### Option A: Pure library / unit tests only (no FFI, no native binary)
```sh
blood pkg add github:ahmethacibalgil/blood-tls-client@v0.1.0 --name tls_client --path core --caps Random
```
Manifest snippet:
```blood
Package {
    name: "my_lib"
    caps: [.Random]
    deps: [
        Dep {
            name: "tls_client"
            source: .Git { url: "https://github.com/ahmethacibalgil/blood-tls-client.git", tag: "v0.1.0", path: "core" }
            caps: [.Random]
        }
    ]
}
```

### Option B: Live HTTP app (requires user approval for `allow_ffi: true`)
```sh
blood pkg add github:ahmethacibalgil/blood-tls-client@v0.1.0 --name tls_client --path core --caps Random
blood pkg add github:ahmethacibalgil/blood-tls-client@v0.1.0 --name tls_client.native --path native --allow-ffi --caps Random
```
Manifest snippet:
```blood
Package {
    name: "my_app"
    entry: "my_app.main"
    caps: [.Random, .Stdio]
    deps: [
        Dep {
            name: "tls_client"
            source: .Git { url: "https://github.com/ahmethacibalgil/blood-tls-client.git", tag: "v0.1.0", path: "core" }
            caps: [.Random]
        }
        Dep {
            name: "tls_client.native"
            source: .Git { url: "https://github.com/ahmethacibalgil/blood-tls-client.git", tag: "v0.1.0", path: "native" }
            allow_ffi: true
            caps: [.Random]
        }
    ]
}
```

Then run `blood pkg lock`.

## 5. Wire Layers
- Production `main`:
  ```blood
  provide { tls_client.native.Sys, tls_client.native.Live } {
      // call tls_client.send / get / post / Session...
  }
  ```
- Unit tests (no FFI, no network):
  ```blood
  let stub = tls_client.Response { status: 200u16, protocol: "h2", body: .Text("ok") }
  provide { tls_client.Transport.Fixed(move stub) } {
      let resp = tls_client.get("https://example.com")?
      assert resp.text()? == "ok"
  }
  ```

## 6. API Cheat Sheet (`namespace tls_client`)
- **HTTP verbs** (`needs { tls_client.Transport } fails { tls_client.Error }`):
  `send(req)`, `get(url)`, `post(url, move body)`, `put(url, move body)`, `patch(url, move body)`, `delete(url)`, `head(url)`, `options(url)`, `destroy_all()`.
- **`Request` builders** (all take `move r: Request`):
  `Request.new(method, url)`, `.with_profile(p)`, `.with_header(k, v)`, `.with_headers(move map)`, `.with_header_order(move vec)`, `.with_cookie(move c)`, `.with_query(k, v)`, `.with_queries(params)`, `.with_text_body(s)`, `.with_bytes_body(move vec)`, `.with_form_body(fields)`, `.with_json_body(value)`, `.with_bearer_auth(token)`, `.with_basic_auth(user, pass)`, `.with_proxy(url)`, `.with_session_id(id)`, `.with_timeout_ms(ms)`, `.with_follow_redirects(b)`, `.with_force_http1(b)`, `.with_disable_http3(b)`, `.with_insecure_skip_verify(b)`, `.with_response_as_bytes(b)`, `.with_without_cookie_jar(b)`, `.with_custom_tls(move cfg)`, `.with_transport_options(move opts)`.
- **`Body`:** `.Text(str)`, `.Bytes(Vec<u8>)`, `.is_bytes()`.
- **`Response`:** fields `status: u16`, `target: str`, `protocol: str`, `headers: Map<str, Vec<str>>`, `cookies: Map<str, str>`, `session_id: Option<str>`, `body: Body`; methods `.is_success()`, `.text()?`, `.bytes()`, `.as_text()`, `.as_bytes()`, `.json<T>()?`, `.header(name)` (ASCII case-insensitive), `.header_values(name)`.
- **`Session` (`linear struct`):**
  `SessionConfig.default()` + `.with_profile`, `.with_header`, `.with_bearer_auth`, `.with_basic_auth`, `.with_header_order`, `.with_proxy`, `.with_timeout_ms`, `.with_follow_redirects`, `.with_insecure_skip_verify`, `.with_response_as_bytes`, `.with_without_cookie_jar`.
  `Session.new(move cfg)?` (`needs { std.sys.Random }`), `Session.with_id(id, move cfg)?`, `.id()`, `.send(req)?`, `.get/.post/.put/.patch/.delete/.head/.options`, `.cookies(url)?`, `.add_cookies(url, move cookies)?`, `Session.close(move s)?`, `Session.close_quiet(move s)`.
- **`Error`:** `Error { kind: Error.Kind, message: str }` where `Error.Kind` is `Ffi | Transport | Json | Malformed | Timeout | InvalidConfig`.
- **`Profile`:** `Chrome120..Chrome154`, `Brave146`, `Firefox120..Firefox148`, `Safari15_6_1`, `Safari16_0`, `Safari27_2`, `SafariIpad15_6`, `SafariIos16_0..SafariIos26_0`, `Opera89..Opera91`, `OkHttp4Android11..13`, `Cloudscraper`, `Custom(str)`.

## 7. Critical Pitfalls (Do Not Skip)
1. **Consume every `Session`:** `Session` is a `linear struct`. Always write `defer tls_client.Session.close_quiet(move s)` immediately after creation (or call `Session.close(move s)?` on every exit path).
2. **Session cookies require `expires: .None`:** Never pass `expires: .Some(0)` — Go's `Timestamp.UnmarshalJSON` parses `0` as `1970-01-01` and immediately evicts the cookie. `Cookie.new(name, value)` leaves `expires: .None`.
3. **Initialize a session before mutating cookies:** `libtls-client` creates the session entry on the first HTTP request using that `session_id`; call e.g. `s.get(url)?` before `s.add_cookies(url, ...)?`.
4. **`CustomTls` TLS 1.3 fields:** Supply `supported_signature_algorithms`, `supported_versions`, `key_share_curves`, `cert_compression_algos`, `alpn_protocols`, and `alps_protocols` together with `ja3_string`, and set `random_tls_extension_order: false` on the `Request` (see `examples/custom_ja3/main.blood`).
5. **No `requestAsync`/`waitNext` in v1.18.1:** Native calls are synchronous blocking cgo calls and do not yield Blood `PoolTasks` worker slots. Keep `timeout_ms` bounded (default `30000`).
6. **Signal handlers:** If Go's runtime and Blood's crash-trace `sigaction` handler conflict on your host, run with `BLOOD_BACKTRACE=0`.
7. **macOS `install_name`:** Raw upstream `.dylib` files have the wrong Mach-O `LC_ID_DYLIB`; always install via `native/fetch_or_build.sh --install`, which runs `install_name_tool` + ad-hoc `codesign`.

## 8. Verify Setup
```sh
blood check
blood lint
blood test
```
For a quick live check against `https://tls.peet.ws/api/all`:
```sh
blood run fingerprint.main
```
