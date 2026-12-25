# Examples

Each folder is a standalone workspace member that depends on `tls_client` (pure core) and `tls_client.native` (`allow_ffi: true`).

Before running any example, make sure the native shared library is installed:

```sh
./native/fetch_or_build.sh --install
```

| Example | Command | What it shows |
|---|---|---|
| `fingerprint` | `blood run fingerprint.main` | Compares live JA3, JA4, and HTTP/2 Akamai fingerprints across `Chrome133`, `Firefox135`, and `Safari27_2` against `tls.peet.ws`. |
| `session` | `blood run session.main` | Uses `linear struct Session` with `defer Session.close_quiet(move s)`, persistent cookies, `with_query`, `with_form_body`, and `with_bearer_auth`. |
| `json_api` | `blood run json_api.main` | Sends a typed `@derive(std.Json)` payload, decodes the JSON response, and includes an inline pure `test` using `Transport.Fixed`. |
| `custom_ja3` | `blood run custom_ja3.main` | Sends an explicit JA3 string, HTTP/2 settings, settings order, pseudo-header order, and cert compression config via `CustomTls`. |
| `binary_download` | `blood run binary_download.main` | Fetches a binary PNG with `with_response_as_bytes(true)`, checks its magic bytes via `as_bytes()`, and posts raw non-UTF-8 bytes. |

To run the inline pure mock test inside `json_api` without hitting the network:

```sh
blood test json_api
```

If your macOS firewall blocks outbound TCP from newly compiled binaries, allow the built executable or run on Linux/another host with outbound access.
