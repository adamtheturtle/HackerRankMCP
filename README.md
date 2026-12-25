# HackerRankMCP

An unofficial, embeddable Model Context Protocol provider and standalone server for the HackerRank for Work REST API.

HackerRankMCP exposes every documented HackerRank for Work API operation, including ATS integrations and SCIM provisioning.
Read tools are enabled by default.
Writes require explicit configuration.
Credentials remain in the host application or the standalone server's environment/configuration file and are never returned to clients.

## Installation

```swift
.package(
    url: "https://github.com/adamtheturtle/HackerRankMCP.git",
    from: "0.7.0"
)
```

Add the `HackerRankMCP` product to an application target, or install and run the bundled `hackerrank-mcp` executable.

## Embedding

```swift
import HackerRankMCP
import MCP

let account = HackerRankMCPAccount(name: "Work", token: token)
let accounts = try HackerRankMCPAccountSet(accounts: [account])
let provider = HackerRankProvider(accountSet: accounts)
let server = Server(name: "My HackerRank integration", version: "1.0.0")
await provider.registerTools(on: server)
```

## Standalone server

```sh
HACKERRANK_API_TOKEN=your-token swift run hackerrank-mcp
```

Optional variables:

- `HACKERRANK_ACCOUNT_NAME`
- `HACKERRANK_BASE_URL` (HTTPS only)
- `HACKERRANK_MCP_CONFIG`

The JSON configuration format supports multiple accounts:

```json
{
  "accounts": [
    {
      "name": "Work",
      "token": "secret",
      "base_url": "https://www.hackerrank.com",
      "default": true
    }
  ]
}
```

Released archives include the SDK data bundle beside the executable.
Keep that bundle with the binary when installing it.
Run `hackerrank-mcp --check-installation` to verify the bundled API catalogue without credentials or network requests.
`hackerrank-mcp --version` prints the server version without starting it.

## Products

- `HackerRankMCP`: account configuration and reusable ``HackerRankProvider``.
- `hackerrank-mcp`: stdio server for editors, agents, and MCP clients.

## Security

- Write tools require `HACKERRANK_MCP_ALLOW_WRITES=true`, or `allowWrites: true` when embedding.
- Tokens are never included in MCP results.
- Custom base URLs must use HTTPS and cannot contain credentials.
- SCIM uses `HACKERRANK_SCIM_API_TOKEN`, or an account-specific `scim_token` in the JSON configuration.
- Provisioning credentials are separate from ordinary API tokens and are never returned in results.

## Requirements

- Swift 6.4+
- macOS 15+

## License

MIT.
See [LICENSE](LICENSE).

## Project AI prompts

`list_questions` includes `custom_system_prompt` when HackerRank returns it.
An empty string is preserved, and an absent value appears as JSON null.
Enable writes and use `api_update_question` to set the prompt in the request body.

## Read coverage

For fullstack interview questions, `get_interview_artifacts` returns `ai_session_archives` inside each applicable question’s `artifacts` object.
These signed workspace ZIP URLs expire after one hour and are ordered oldest first.
The separate `ai_sessions_url` descriptor can be unavailable while the combined ZIP is being prepared.

The provider exposes all documented v3 read routes: resource details, global candidate search, per-test candidate search, user search, team memberships, test inviters, invite and interview templates, interview transcripts, Interviews V2 artifacts and notes, and offset/cursor audit logs.
New read tools preserve the complete API JSON response and pagination metadata.
Artifact reads distinguish available metadata from the pending response and retry delay.
The `api_` catalogue adds all 76 operations, including writes and SCIM provisioning.
Each tool accepts nested `path`, `query` and `body` objects with schemas generated from the official contract.
Responses retain HTTP status, headers and JSON, including empty and pending results.

The package uses HackerRankKit 0.13.0 for the complete API contract.


## Embedding in HackerBuddy

`HackerRankToolProvider` provides the embedded tool catalogue and handles requests.
Its public initializer accepts a main-actor `context` closure and an asynchronous `makeClient` closure.
The context supplies a fresh `HackerRankMCPContext` containing accounts and the current selection for each call.
The client factory can use the host's authenticated session or a mock backend.
Credentials stay in the host's account store.

HackerBuddy supplies these closures from its Keychain account store and keeps its activity log, account resource and triage prompt in an app adapter.
The library preserves its friendly tool names and result formats, including test-scoped `search_candidates`.
The standalone `HackerRankProvider` entrypoint retains global `search_candidates` and its existing list response formats.
Both entrypoints use the same canonical `api_` tools and friendly write tools.
Writes remain disabled by default, including direct calls to tools that are not advertised.

Release order: HackerRankKit, then HackerRankMCP, then HackerBuddy.
HackerBuddy consumes released SDK and MCP package versions.

## Question writes

Friendly question tools use the SDK's known API type values, including `code`, `whiteboard`, and `fullstack`.
The `textAns` spelling is preserved when normalizing friendly input.
Replace the old `coding` input with `code`.
Choose the appropriate API type for formerly `subjective` questions.
Known unsupported types reject custom system prompts before a write, including empty-string clears.
The complete `api_` tools retain the raw API surface for future type values.

Friendly metadata updates read the current question and preserve required fields and original answer representations.
Omitted fields retain their current values.
Explicit empty strings, empty lists, and zero remain selected changes.
Incomplete or malformed required metadata prevents the PUT.
The read and write are separate requests without concurrency locking.
Write access remains disabled by default.
