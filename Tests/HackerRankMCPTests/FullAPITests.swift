import Foundation
import HackerRankKit
import HackerRankKitMock
@testable import HackerRankMCP
import MCP
import Testing

struct FullAPITests {
    private func makeServer(embedded: Bool, account: HackerRankMCPAccount) async throws -> Server {
        let client = await MainActor.run { HackerRankClient.mock(key: "full-api-\(UUID().uuidString)") }
        let server = Server(name: "Test", version: "1")
        if embedded {
            let provider = HackerRankToolProvider(allowWrites: true, context: {
                HackerRankMCPContext(accounts: [account], currentAccountID: account.id)
            }, makeClient: { _ in client })
            for tool in provider.tools {
                await server.addTool(tool) { arguments, _ in
                    await provider.callTool(tool.name, arguments: arguments)
                }
            }
        } else {
            let provider = try HackerRankProvider(
                accountSet: HackerRankMCPAccountSet(accounts: [account]),
                clientCache: HackerRankClientCache { _ in client }, allowWrites: true
            )
            await provider.registerTools(on: server)
        }
        return server
    }

    @Test(arguments: [false, true])
    func `all 76 documented operations are advertised and runnable with writes enabled`(embedded: Bool) async throws {
        let account = HackerRankMCPAccount(name: "Demo", token: "v3-synthetic", scimToken: "scim-synthetic")
        let server = try await makeServer(embedded: embedded, account: account)
        let (clientTransport, serverTransport) = InMemoryTransport.makePair()
        let session = Client(name: "Test", version: "1")
        try await server.start(transport: serverTransport)
        _ = try await session.connect(transport: clientTransport)
        let catalogue = try HackerRankClient.apiCatalogue()
        let tools = try await session.listTools().tools
        #expect(Set(tools.filter { $0.name.hasPrefix("api_") }.map(\.name)) == Set(catalogue.operations.map(\.id)))
        for operation in catalogue.operations {
            var path: [String: Value] = [:]
            var query: [String: Value] = [:]
            for parameter in operation.parameters {
                if parameter.location == "path" {
                    path[parameter.name] = .string("1")
                }
                if parameter.location == "query", parameter.required {
                    query[parameter.name] = .string("1")
                }
            }
            var arguments: [String: Value] = ["path": .object(path), "query": .object(query)]
            if operation.bodyRequired {
                arguments["body"] = .object([:])
            }
            let result = try await session.callTool(name: operation.id, arguments: arguments)
            #expect(result.isError != true, "\(operation.id) must have a runnable handler")
            let text = result.content.compactMap { content -> String? in
                if case let .text(text, _, _) = content {
                    return text
                }
                return nil
            }.joined()
            #expect(!text.contains(account.token))
            #expect(!text.contains(account.scimToken ?? "not-a-real-token"))
        }
        await session.disconnect()
        await server.stop()
    }

    @Test func `disabled writes cannot be invoked by name`() async throws {
        let account = HackerRankMCPAccount(name: "Demo", token: "synthetic")
        let provider = try HackerRankProvider(accountSet: HackerRankMCPAccountSet(accounts: [account]))
        let tools = provider.tools
        #expect(!tools.contains { $0.name == "api_create_user" })
        let result = await provider.callTool("api_create_user", arguments: ["body": .object([:])])
        #expect(result.isError == true)
        #expect(tools.allSatisfy { $0.annotations.readOnlyHint == true })
    }

    @Test func `write configuration and separate provisioning credentials load explicitly`() throws {
        #expect(try hackerRankMCPWritesEnabled(environment: [:]) == false)
        #expect(try hackerRankMCPWritesEnabled(environment: ["HACKERRANK_MCP_ALLOW_WRITES": "true"]))
        #expect(throws: HackerRankMCPConfigError.self) {
            try hackerRankMCPWritesEnabled(environment: ["HACKERRANK_MCP_ALLOW_WRITES": "yes"])
        }
        let accounts = try loadHackerRankMCPAccounts(environment: [
            "HACKERRANK_API_TOKEN": "v3-synthetic", "HACKERRANK_SCIM_API_TOKEN": "scim-synthetic"
        ])
        #expect(accounts.accounts.first?.scimToken == "scim-synthetic")
    }
}
