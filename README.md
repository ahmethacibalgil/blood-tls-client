# blood-tls-client

[![BloodPkg](https://bloodpkg.org/badge/ahmethacibalgil/blood-tls-client.svg)](https://bloodpkg.org/pkg/ahmethacibalgil/blood-tls-client/)

An HTTP client library for [Blood](https://github.com/anomalyco/blood) with browser TLS, JA3/JA4, HTTP/2, and HTTP/3 fingerprints.

[![CI](https://github.com/ahmethacibalgil/blood-tls-client/actions/workflows/ci.yml/badge.svg)](https://github.com/ahmethacibalgil/blood-tls-client/actions/workflows/ci.yml)
![Blood v0.0.26](https://img.shields.io/badge/Blood-v0.0.26-991b1b)
![tls-client v1.18.1](https://img.shields.io/badge/tls--client-v1.18.1-0f172a)
![License: MIT](https://img.shields.io/badge/license-MIT-15803d)

![Verified live fingerprint comparison from blood run fingerprint.main](docs/assets/fingerprint-demo.svg)

---

## Quick setup with an AI agent

Don't want to configure the native library and `package.blood` yourself? Paste this into your coding agent:

```text
Install and configure blood-tls-client from https://github.com/ahmethacibalgil/blood-tls-client (read AGENTS.md first). Set up libtls-client for this OS, add tls_client and tls_client.native to package.blood, lock dependencies, and verify with a working test.
```

For full machine-readable instructions, see [AGENTS.md](AGENTS.md).

---

## Why this layout?

The repository is split into two packages following Blood's pure-core / thin-FFI pattern (`pkg/blas` + `pkg/blas/cblas`):

![blood-tls-client architecture diagram](docs/assets/architecture.svg)

- **`tls_client` (`core/`):** pure Blood, zero FFI, incremental test verdict cache enabled, Wasm-safe. Contains all types, profiles, error/redaction helpers, query/form/auth builders, JSON/Base64 codecs, `Transport` service, `Transport.Fixed` mock layer, and `linear struct Session`.
- **`tls_client.native` (`native/`):** thin trusted C-ABI binding to [`bogdanfinn/tls-client`](https://github.com/bogdanfinn/tls-client) v1.18.1 (`libtls-client`), providing `tls_client.native.Sys` and `tls_client.native.Live` for `tls_client.Transport`.

> [!WARNING]
> **Pre-alpha & experimental.** Blood itself has no backward compatibility before 1.0 and known ownership-checker gaps. This library is tested with Blood `v0.0.26` on macOS arm64. Pin your toolchain (`toolchain: "0.0.26"` in `workspace.blood`). Note that Blood's own unaudited TLS stack (`pkg/tls`, `std.crypto`) is **not** used here — all TLS handshakes and certificate checks run inside `bogdanfinn/tls-client` (Go `utls` / `crypto/tls`).

---

## Installation

### 1. Fetch or build `libtls-client` (live requests only)

```sh
./native/fetch_or_build.sh --install
```

On **macOS** (`arm64` host; Intel `x86_64` is cross-compile only in Blood `v0.0.26`), the script downloads the pinned `v1.18.1` release, verifies its SHA-256 checksum (fail-closed), rewrites the Mach-O install name to `@rpath/libtls-client.dylib` via `install_name_tool` and ad-hoc signs on a staging copy, then atomically copies it into `/opt/homebrew/lib` (or `/usr/local/lib`) so deleting the download folder never leaves a dangling symlink.

On **Linux** (`x86_64` / `arm64`), Blood rejects `$ORIGIN` in manifest `ld_flags`. Running `./native/fetch_or_build.sh --install` installs into `/usr/local/lib` when writable, or prints the exact `sudo` command and exits non-zero:

```sh
sudo install -m 0755 native/libtls-client.so /usr/local/lib/libtls-client.so && sudo ldconfig
# or: LD_LIBRARY_PATH="$PWD/native" ./your_binary
```

To build `libtls-client` from Go source instead of using the prebuilt release (requires `go` and a C compiler; verifies the pinned `v1.18.1` commit SHA and builds with `-mod=readonly`):

```sh
./native/fetch_or_build.sh build --install
```

### 2. Add the package dependencies

Via `blood pkg add`:

```sh
# Pure core only (no FFI, no native binary required)
blood pkg add github:ahmethacibalgil/blood-tls-client@v0.2.3 --name tls_client --path core --caps Random

# Optional live FFI backend
blood pkg add github:ahmethacibalgil/blood-tls-client@v0.2.3 --name tls_client.native --path native --allow-ffi --caps Random
```

> [!NOTE]
> If you add **only** `tls_client.native` (for example from [blood.supply/registry](https://blood.supply/registry/)) without adding `tls_client` as a direct dependency, add a root `Grant { via: ["tls_client.native", "tls_client"], caps: [.Random] }` in `workspace.blood` (or `package.blood`) so Blood approves `tls_client`'s `.Random` capability for `Session.new`.

Or in `package.blood` directly:

**Pure library / unit tests (zero FFI, no `allow_ffi`):**

```blood
Package {
    name: "my_lib"
    caps: [.Random]
    deps: [
        Dep {
            name: "tls_client"
            source: .Git { url: "https://github.com/ahmethacibalgil/blood-tls-client.git", tag: "v0.2.3", path: "core" }
            caps: [.Random]
        }
    ]
}
```

**Live network app (explicitly opts into FFI):**

```blood
Package {
    name: "my_app"
    entry: "my_app.main"
    caps: [.Random, .Stdio]
    deps: [
        Dep {
            name: "tls_client"
            source: .Git { url: "https://github.com/ahmethacibalgil/blood-tls-client.git", tag: "v0.2.3", path: "core" }
            caps: [.Random]
        }
        Dep {
            name: "tls_client.native"
            source: .Git { url: "https://github.com/ahmethacibalgil/blood-tls-client.git", tag: "v0.2.3", path: "native" }
            allow_ffi: true
            caps: [.Random]
        }
    ]
}
```

---

## Usage guide

### 1. One-off GET with a browser profile

```blood
namespace my_app

pub fn main() -> u8 needs { std.sys.Stdio } {
    provide { tls_client.native.Sys, tls_client.native.Live } {
        try {
            let req = tls_client.Request.new(.Get, "https://tls.peet.ws/api/all")
                .with_profile(.Chrome133)
                .with_header("accept", "application/json")
            let resp = tls_client.send(req)?
            std.sys.Stdio.write_out("${resp.status} ${resp.protocol}\n")?
            0u8
        } catch {
            tls_client.Error { kind, message } => {
                std.sys.Stdio.eprintln("error ($kind): $message")
                1u8
            }
            std.sys.IoError { kind, .. } => {
                std.sys.Stdio.eprintln("io error: $kind")
                1u8
            }
        }
    }
}
```

### 2. Persistent session and cookie jar (`linear struct`)

`Session` is a `linear struct`: the compiler requires consuming it via `Session.close(move s)` or `Session.close_quiet(move s)` so Go-side session entries cannot be silently leaked.

```blood
let cfg = tls_client.SessionConfig.default()
    .with_profile(.Firefox135)
    .with_header("accept-language", "en-US,en;q=0.9")

let s = tls_client.Session.new(move cfg)?
defer tls_client.Session.close_quiet(move s)

// First request initializes the session entry inside libtls-client.
let _ = s.get("https://httpbin.org/cookies")?
let _ = s.add_cookies("https://httpbin.org", [tls_client.Cookie.new("sid", "abc")])?
let resp = s.get("https://httpbin.org/cookies")?
let jar = s.cookies("https://httpbin.org")?
```

### 3. Typed JSON POST and response decoding

```blood
@derive(std.Eq, std.Show, std.Json)
priv struct Event {
    service: str
    attempt: u64
}

let req = tls_client.Request.new(.Post, "https://httpbin.org/post")
    .with_profile(.Chrome133)
    .with_header_order(["content-type", "accept"])
    .with_json_body(Event { service: "demo", attempt: 1u64 })
let resp = tls_client.send(req)?
let content_type = resp.header("content-type") ?? ""
let body = resp.text()?
```

Use `resp.json<T>()?` to decode directly into any `@derive(std.Json)` struct.

### 4. Query parameters, form bodies, and auth

```blood
let req = tls_client.Request.new(.Post, "https://httpbin.org/post")
    .with_query("q", "blood tls")
    .with_queries([("lang", "en"), ("page", "1")])
    .with_bearer_auth("tok_123")
    .with_form_body([("user", "alice smith"), ("mode", "session")])
let resp = tls_client.send(req)?
```

`with_basic_auth(username, password)` and `SessionConfig.with_bearer_auth` / `with_basic_auth` are also provided.

### 5. Proxies with automatic credential redaction

```blood
let req = tls_client.Request.new(.Get, "https://httpbin.org/ip")
    .with_proxy("http://user:pass@127.0.0.1:8080")
    .with_timeout_ms(10000u64)
```

HTTP, HTTPS, and SOCKS5 proxies are supported. If a request fails, all `scheme://user:pass@host` credentials (including Go-normalized/percent-encoded proxy URLs and `Request.url` userinfo) are automatically redacted to `scheme://***@host` in `Error.message`.

### 6. Binary downloads and raw byte uploads

`Body.Bytes` encodes request bodies as standard Base64 (`isByteRequest: true`). Setting `with_response_as_bytes(true)` requests Base64 output (`isByteResponse: true`) and decodes `tls-client`'s `data:<mime>;base64,...` wrapper back into raw bytes so non-UTF-8 payloads never trip UTF-8 validation.

```blood
let payload: Vec<u8> = [0x00u8, 0xFFu8, 0x80u8, 0x42u8]
let req = tls_client.Request.new(.Post, "https://httpbin.org/post")
    .with_header("content-type", "application/octet-stream")
    .with_bytes_body(move payload)
    .with_response_as_bytes(true)
let resp = tls_client.send(req)?
let raw_bytes: [u8] = resp.as_bytes()
```

### 7. Custom JA3 and HTTP/2 settings

```blood
let h2: Map<str, u32> = Map.new()
h2.insert("HEADER_TABLE_SIZE", 65536u32)
h2.insert("MAX_CONCURRENT_STREAMS", 1000u32)
h2.insert("INITIAL_WINDOW_SIZE", 6291456u32)
h2.insert("MAX_HEADER_LIST_SIZE", 262144u32)

let tls = tls_client.CustomTls {
    ja3_string: .Some("771,2570-4865-4866-4867-49195-49199-49196-49200-52393-52392-49171-49172-156-157-47-53,2570-0-23-65281-10-11-35-16-5-13-18-51-45-43-27-17513-2570-21,2570-29-23-24,0"),
    h2_settings: .Some(h2),
    h2_settings_order: .Some(["HEADER_TABLE_SIZE", "MAX_CONCURRENT_STREAMS", "INITIAL_WINDOW_SIZE", "MAX_HEADER_LIST_SIZE"]),
    supported_signature_algorithms: .Some(["ECDSAWithP256AndSHA256", "PSSWithSHA256", "PKCS1WithSHA256", "ECDSAWithP384AndSHA384", "PSSWithSHA384", "PKCS1WithSHA384", "PSSWithSHA512", "PKCS1WithSHA512"]),
    supported_versions: .Some(["GREASE", "1.3", "1.2"]),
    key_share_curves: .Some(["GREASE", "X25519"]),
    cert_compression_algos: .Some(["brotli"]),
    alpn_protocols: .Some(["h2", "http/1.1"]),
    alps_protocols: .Some(["h2"]),
    pseudo_header_order: .Some([":method", ":authority", ":scheme", ":path"]),
    connection_flow: .Some(15663105u32),
}
let req = tls_client.Request.new(.Get, "https://tls.peet.ws/api/all")
    .with_custom_tls(move tls)
    .with_random_tls_extension_order(false)
let resp = tls_client.send(req)?
```

### 8. Pure unit testing without FFI or network

```blood
test "client helper parses 200 OK offline" {
    let stub = tls_client.Response { status: 200u16, protocol: "h2", body: .Text("ok") }
    provide { tls_client.Transport.Fixed(move stub) } {
        let resp = tls_client.get("https://example.com")?
        assert resp.text()? == "ok"
    }
}
```

---

## Runnable examples

See [examples/README.md](examples/README.md) for setup notes:

| Example | Command | Focus |
|---|---|---|
| `fingerprint` | `blood run fingerprint.main` | Compare live JA3, JA4, and H2 hashes (`Chrome133`, `Firefox135`, `Safari27_2`). |
| `session` | `blood run session.main` | `linear struct Session`, cookie jar, query params, form body, bearer auth. |
| `json_api` | `blood run json_api.main` | Typed `@derive(std.Json)` API call + inline mock `test` (`blood test json_api`). |
| `custom_ja3` | `blood run custom_ja3.main` | Explicit JA3 string, HTTP/2 settings, pseudo-header order. |
| `binary_download` | `blood run binary_download.main` | Binary PNG magic-byte check + raw non-UTF-8 POST round-trip. |

---

## Supported profiles

`Profile` includes 33 presets verified against `bogdanfinn/tls-client` v1.18.1 plus `Profile.Custom(str)`:

| Family | Variants |
|---|---|
| Chrome | `Chrome120`, `Chrome124`, `Chrome131`, `Chrome133` (default), `Chrome144`, `Chrome146`, `Chrome150`, `Chrome152`, `Chrome154` |
| Brave | `Brave146` |
| Firefox | `Firefox120`, `Firefox123`, `Firefox132`, `Firefox133`, `Firefox135`, `Firefox147`, `Firefox148` |
| Safari / iOS | `Safari15_6_1`, `Safari16_0`, `Safari27_2`, `SafariIpad15_6`, `SafariIos16_0`, `SafariIos17_0`, `SafariIos18_0`, `SafariIos18_5`, `SafariIos26_0` |
| Opera | `Opera89`, `Opera90`, `Opera91` |
| Mobile / Other | `OkHttp4Android11`, `OkHttp4Android12`, `OkHttp4Android13`, `Cloudscraper`, `Custom(str)` |

---

## Known limitations & honest trade-offs

This is a practical v0.1 wrapper, not a drop-in replacement for `curl_cffi`'s async C core. Known trade-offs:

- **Go runtime and GC:** Linking `libtls-client` embeds Go's runtime and garbage collector alongside Blood (~12 MB shared library, native targets only; `wasm32` is supported only for the pure `tls_client` core).
- **JSON/Base64 FFI overhead:** Every request and response crosses the C ABI as JSON (binary payloads use Base64). Great for API and scraping workloads; not intended for multi-hundred-MB streaming downloads.
- **Synchronous blocking cgo calls:** `bogdanfinn/tls-client` v1.18.1 does not export `requestAsync`/`waitNext`. Calls block the current OS thread and do not yield Blood `PoolTasks` worker slots. Keep `timeout_ms` bounded (default `30000`).
- **Capability sandbox boundary:** Core `tls_client` has zero FFI and keeps Blood's incremental test verdict cache active. Once you add `tls_client.native` with `allow_ffi: true`, Go opens OS sockets outside Blood's `caps: [.Net]` and `std.sim.SimNet` controls.
- **Signal handlers:** Go's cgo runtime and Blood's crash-trace handler both install POSIX `sigaction` handlers. If you hit signal conflicts under heavy Go runtime load, run with `BLOOD_BACKTRACE=0`.
- **Memory freeing:** Every normal and error JSON `*char` returned by `libtls-client` is tracked in Go by its JSON `"id"` field. `native/ffi.blood` calls `tls_client.extract_json_id(raw)` and invokes `freeMemory(id)` before full JSON decoding so decode failures never leak Go heap entries. (Upstream's rare `json.Marshal` fallback returns an untracked raw error string with no `"id"`.)
- **Session cookies:** `Cookie.expires` is `Option<i64>` and omitted when `.None`. Passing `expires: .Some(0)` is rejected with `Error.Kind.InvalidConfig` (Go's `Timestamp.UnmarshalJSON` would treat `0` as `1970-01-01` and immediately evict the cookie). Go's zero-time sentinel (`-62135596800`) on decoded session cookies is normalized back to `.None` so `s.cookies(url)` -> `s.add_cookies(url, ...)` round-trips cleanly. Note also that per-request `Request.cookies` are persisted into the session cookie jar by `libtls-client` whenever `without_cookie_jar` is `false`.
- **Session reuse limits:** Once a `Session`'s first request creates the Go client, upstream `handleModification` only updates `proxy_url` and `follow_redirects` on subsequent requests. Configure client-level settings (`profile`, `custom_tls`, `timeout_ms`, `force_http1`, `disable_http3`, `insecure_skip_verify`, `without_cookie_jar`, `transport_options`) on `SessionConfig` up front. (Since `v0.2.0`, `Request` override fields use `Option<T>`, so explicit per-request values—including default sentinel values like `30000` ms or `Profile.Chrome133`—override `SessionConfig` cleanly without `&&`/`||` traps.)
- **No WebSockets in v0.1/v0.2:** `wsConnect`/`wsRead`/`wsWrite`/`wsClose`/`wsStats` are intentionally omitted from the binding surface.
- **Platform verification:** Developed and live-tested on macOS `arm64`. Linux (`x86_64` and `arm64`) are wired into GitHub Actions; Windows `.dll` support is not yet tested.

> [!NOTE]
> A future v0.2 could explore a non-blocking Unix-socket sidecar with a binary frame protocol to isolate Go's GC, restore full `PoolTasks` concurrency, eliminate `allow_ffi`, and remove Base64 overhead.

---

## Testing

```sh
blood check
blood lint
blood test core/wire_tests.blood
blood test
BLOOD_TLS_LIVE_TESTS=1 blood test --show-output
```

Default `blood test` runs all offline codec, scanner, redaction, mock-layer, and local FFI (`destroyAll`, `destroySession`, invalid-URL error loop) tests without public internet access. Setting `BLOOD_TLS_LIVE_TESTS=1` enables live fingerprint, binary PNG/POST round-trip, query/form/auth, `CustomTls`, and session cookie jar tests.

GitHub Actions (`.github/workflows/ci.yml`) runs `blood check`, `blood lint`, `blood test core/wire_tests.blood`, `blood test`, and builds all 5 examples on `macos-15` (arm64), `ubuntu-24.04` (x86_64), and `ubuntu-24.04-arm` (arm64).

## License

MIT. See [LICENSE](LICENSE).
