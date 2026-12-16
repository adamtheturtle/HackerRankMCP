//
//  EmbeddedToolContractTests.swift
//  hackerbuddy-macosTests
//

import Foundation
import HackerRankKit
import HackerRankKitMock
@testable import HackerRankMCP
import MCP
import MCPKit
import Testing

// swiftlint:disable file_length type_body_length
/// Coverage for the HackerBuddy MCP tool catalogue (#9). Uses a seeded **demo** account so the
/// tools dispatch through the in-process mock — no live credentials, deterministic results.
@MainActor
struct EmbeddedToolContractTests {
    @Test func `bounded search stops cursor cycles and deduplicates ids`() {
        var progress = BoundedSearchProgress<String>()
        let first = progress.accept(["one", "two"], next: "next", id: { $0 })
        let repeated = progress.accept(["one", "two"], next: "next", id: { $0 })

        #expect(first.items == ["one", "two"])
        #expect(first.next == "next")
        #expect(repeated.items.isEmpty)
        #expect(repeated.next == nil)
    }

    @Test func `bounded search stops when a page repeats its starting cursor`() {
        var progress = BoundedSearchProgress<String>(initialCursor: "resume-here")
        let page = progress.accept(["one"], next: "resume-here", id: { $0 })

        #expect(page.items == ["one"])
        #expect(page.next == nil)
    }

    @Test func `bounded search continues after a duplicate-only page`() {
        var progress = BoundedSearchProgress<String>()
        _ = progress.accept(["one"], next: "page-2", id: { $0 })
        let duplicatePage = progress.accept(["one"], next: "page-3", id: { $0 })

        #expect(duplicatePage.items.isEmpty)
        #expect(duplicatePage.scanned == 1)
        #expect(duplicatePage.next == "page-3")
    }

    private func provider() -> HackerRankToolProvider {
        embeddedProvider(makeStore: {
            EmbeddingTestStore(accounts: [HackerRankMCPAccount(name: "Demo", token: "demo")])
        })
    }

    /// A provider with the write opt-in on (#73), backed by the same seeded demo/mock store.
    private func writeProvider() -> HackerRankToolProvider {
        embeddedProvider(allowWrites: true, makeStore: {
            EmbeddingTestStore(accounts: [HackerRankMCPAccount(name: "Demo", token: "demo")])
        })
    }

    /// The first text block of a tool result.
    private func text(_ result: CallTool.Result) -> String {
        for content in result.content {
            if case let .text(value, _, _) = content {
                return value
            }
        }
        return ""
    }

    @Test func `tools advertise the read-only catalogue`() async {
        let names = await provider().tools().map(\.name)
        #expect(names.contains("list_accounts"))
        #expect(names.contains("list_tests"))
        #expect(names.contains("list_questions"))
        #expect(names.contains("list_interviews"))
        #expect(names.contains("list_candidates"))
        #expect(names.contains("list_users"))
        #expect(names.contains("list_teams"))
        // Every tool is flagged read-only.
        let tools = await provider().tools()
        #expect(tools.allSatisfy { $0.annotations.readOnlyHint == true })
    }

    @Test func `list_users returns the organisation's members`() async {
        let result = await provider().callTool("list_users", arguments: nil)
        let body = text(result)
        #expect(result.isError != true)
        #expect(body.contains("\"users\""))
        #expect(body.contains("rhea@example.com"))
        #expect(body.contains("\"next_cursor\""))
        #expect(!body.contains("\"returned_count\" : 0"))
        #expect(!body.contains("\"count\""))
    }

    @Test func `list_teams returns teams with member counts`() async {
        let result = await provider().callTool("list_teams", arguments: nil)
        let body = text(result)
        #expect(result.isError != true)
        #expect(body.contains("\"teams\""))
        #expect(body.contains("Backend Hiring"))
        #expect(body.contains("\"developers\""))
        #expect(body.contains("\"next_cursor\""))
    }

    @Test func `team counts preserve unknown values`() {
        #expect(HackerRankToolProvider.nullableCount(nil) is NSNull)
        #expect(HackerRankToolProvider.nullableCount(0) as? Int == 0)
        #expect(HackerRankToolProvider.nullableCount(3) as? Int == 3)
    }

    @Test func `list_accounts names the account without exposing a token`() async {
        let result = await provider().callTool("list_accounts", arguments: nil)
        let body = text(result)
        #expect(result.isError != true)
        #expect(body.contains("Demo"))
        #expect(!body.lowercased().contains("token"))
    }

    @Test func `list_accounts exposes merged scope without a current account`() async {
        let store = EmbeddingTestStore(accounts: [
            HackerRankMCPAccount(name: "One", token: "demo"),
            HackerRankMCPAccount(name: "Two", token: "demo")
        ])
        store.showAllAccounts = true
        let result = await embeddedProvider(makeStore: { store }).callTool("list_accounts", arguments: nil)
        let body = text(result)

        #expect(body.contains(#""scope" : "all_accounts""#))
        #expect(!body.contains(#""current" : true"#))
    }

    @Test func `list_tests returns the mock account's tests`() async {
        let result = await provider().callTool("list_tests", arguments: nil)
        let body = text(result)
        #expect(result.isError != true)
        #expect(body.contains("\"tests\""))
        #expect(body.contains("\"account\" : \"Demo\""))
        #expect(body.contains("\"next_cursor\""))
        // The mock tests fixture is non-empty.
        #expect(!body.contains("\"returned_count\" : 0"))
        #expect(!body.contains("\"count\""))
    }

    @Test func `list_interviews returns a continuation cursor`() async {
        let result = await provider().callTool("list_interviews", arguments: nil)
        let body = text(result)
        #expect(result.isError != true)
        #expect(body.contains("\"interviews\""))
        #expect(body.contains("\"next_cursor\""))
    }

    @Test func `list_questions returns a continuation cursor`() async {
        let result = await provider().callTool("list_questions", arguments: nil)
        let body = text(result)
        #expect(result.isError != true)
        #expect(body.contains("\"questions\""))
        #expect(body.contains("\"next_cursor\""))
    }

    @Test func `list_candidates requires a test_id`() async {
        let result = await provider().callTool("list_candidates", arguments: nil)
        #expect(result.isError == true)
        #expect(text(result).contains("test_id"))
    }

    @Test func `list_candidates returns a test's candidates`() async {
        let result = await provider().callTool("list_candidates", arguments: ["test_id": .string("t1")])
        #expect(result.isError != true)
        let body = text(result)
        #expect(body.contains("\"candidates\""))
        #expect(body.contains("\"returned_count\""))
        #expect(!body.contains("\"count\""))
        #expect(body.contains("\"next_cursor\""))
    }

    @Test func `candidate payload preserves an unavailable score`() throws {
        let candidate = try JSONDecoder().decode(
            TestCandidate.self,
            from: Data(#"{"id":"c1","email":"ada@example.com"}"#.utf8)
        )
        let payload = try #require(HackerRankToolProvider.candidatePayload(candidate))

        #expect(payload["score"] is NSNull)
        #expect(payload["score_available"] as? Bool == false)
    }

    @Test func `candidate payload rejects a blank identity`() throws {
        let candidate = try JSONDecoder().decode(
            TestCandidate.self,
            from: Data(#"{"id":" ","email":"ada@example.com"}"#.utf8)
        )
        #expect(HackerRankToolProvider.candidatePayload(candidate) == nil)
    }

    @Test func `an unknown tool is an error`() async {
        #expect(!HackerRankToolProvider.isKnownTool("delete_everything"))
        let result = await provider().callTool("delete_everything", arguments: nil)
        #expect(result.isError == true)
        #expect(text(result).contains("Unknown tool"))
    }

    @Test func `account arguments must be strings`() async {
        for account in [Value.int(7), .bool(true), .array([])] {
            let result = await provider().callTool("list_tests", arguments: ["account": account])
            #expect(result.isError == true)
            #expect(text(result).contains("account"))
            #expect(text(result).contains("string"))
        }
    }

    @Test func `write boolean arguments reject wrong JSON types`() async {
        let sendEmail = await writeProvider().callTool(
            "invite_candidate",
            arguments: [
                "test_id": .string("test-1"), "email": .string("ada@example.com"),
                "send_email": .string("false")
            ]
        )
        let companyAdmin = await writeProvider().callTool(
            "update_user",
            arguments: ["user_id": .string("user-1"), "company_admin": .int(0)]
        )
        for result in [sendEmail, companyAdmin] {
            #expect(result.isError == true)
            #expect(text(result).contains("boolean"))
        }
    }

    @Test func `write integer arguments reject wrong JSON types`() async {
        let team = await writeProvider().callTool(
            "update_team",
            arguments: [
                "team_id": .string("team-1"), "name": .string("Platform"),
                "recruiter_cap": .string("10")
            ]
        )
        let user = await writeProvider().callTool(
            "update_user",
            arguments: ["user_id": .string("user-1"), "tests_permission": .double(2)]
        )
        for result in [team, user] {
            #expect(result.isError == true)
            #expect(text(result).contains("integer"))
        }
    }

    @Test func `advertised tools are recognized for activity logging`() {
        #expect(HackerRankToolProvider.isKnownTool("list_tests"))
        #expect(HackerRankToolProvider.isKnownTool("update_test"))
    }

    @Test func `account resolution accepts UUID casing and rejects unknown targets`() {
        let current = HackerRankMCPAccount(name: "Current", token: "current")
        let target = HackerRankMCPAccount(name: "Target", token: "target")
        let provider = embeddedProvider(makeStore: {
            EmbeddingTestStore(accounts: [current, target])
        })

        #expect(provider.resolveAccount(target.id.uuidString.lowercased())?.id == target.id)
        #expect(provider.resolveAccount("Target")?.id == target.id)
        #expect(provider.resolveAccount(UUID().uuidString) == nil)
        #expect(provider.resolveAccount("Missing") == nil)
    }

    @Test func `duplicate account labels are rejected as ambiguous`() async {
        let first = HackerRankMCPAccount(name: "Duplicate", token: "one")
        let second = HackerRankMCPAccount(name: "Duplicate", token: "two")
        let provider = embeddedProvider(makeStore: {
            EmbeddingTestStore(accounts: [first, second])
        })

        #expect(provider.resolveAccount("Duplicate") == nil)
        let result = await provider.callTool(
            "list_tests",
            arguments: ["account": .string("Duplicate")]
        )
        #expect(result.isError == true)
        #expect(text(result).contains("ambiguous"))
        #expect(text(result).contains("UUID"))
    }

    // MARK: - Search

    @Test func `search_tests finds a matching test`() async {
        let result = await provider().callTool("search_tests", arguments: ["query": .string("Backend")])
        let body = text(result)
        #expect(result.isError != true)
        #expect(body.contains("Backend"))
        #expect(!body.contains("\"count\" : 0"))
        #expect(body.contains("\"next_cursor\""))
    }

    @Test func `bounded search tools advertise and validate continuation cursors`() async throws {
        let tools = await provider().tools()
        for name in [
            "search_tests", "search_questions", "search_interviews", "search_users", "search_candidates"
        ] {
            let tool = try #require(tools.first { $0.name == name })
            let schema = String(describing: tool.inputSchema)
            #expect(schema.contains("cursor"))

            var arguments: [String: Value] = ["query": .string("anything"), "cursor": .string(" \n ")]
            if name == "search_candidates" {
                arguments["test_id"] = .string("t1")
            }
            let result = await provider().callTool(
                name,
                arguments: arguments
            )
            #expect(result.isError == true)
            #expect(text(result).contains("cursor"))
        }
    }

    @Test func `search queries trim surrounding whitespace`() async {
        let result = await provider().callTool(
            "search_tests",
            arguments: ["query": .string(" \n Backend \t")]
        )
        let body = text(result)

        #expect(result.isError != true)
        #expect(body.contains("Backend Engineer Screen"))
        #expect(body.contains(#""query" : "Backend""#))
    }

    @Test func `search_tests returns no matches for an absent term`() async {
        let result = await provider().callTool("search_tests", arguments: ["query": .string("zzz-nope-zzz")])
        let body = text(result)
        #expect(result.isError != true)
        #expect(body.contains("\"count\" : 0"))
        // It still scanned the (non-empty) collection.
        #expect(!body.contains("\"scanned\" : 0"))
    }

    @Test func `search requires a query`() async {
        let result = await provider().callTool("search_tests", arguments: nil)
        #expect(result.isError == true)
        #expect(text(result).contains("query"))
    }

    @Test(arguments: [
        "search_tests", "search_questions", "search_interviews", "search_users", "search_candidates"
    ])
    func `search rejects whitespace-only queries`(_ tool: String) async {
        var arguments: [String: Value] = ["query": .string(" \n\t ")]
        if tool == "search_candidates" {
            arguments["test_id"] = .string("t1")
        }

        let result = await provider().callTool(tool, arguments: arguments)
        #expect(result.isError == true)
        #expect(text(result).contains("non-whitespace"))
    }

    // MARK: - Server-side people/candidate search (#104)

    @Test func `the catalogue advertises the server-side search tools`() async {
        let names = await provider().tools().map(\.name)
        #expect(names.contains("search_users"))
        #expect(names.contains("search_candidates"))
    }

    @Test func `search_users matches a user server-side`() async {
        let result = await provider().callTool("search_users", arguments: ["query": .string("rhea")])
        let body = text(result)
        #expect(result.isError != true)
        #expect(body.contains("rhea@example.com"))
        #expect(body.contains("\"matches\""))
        #expect(!body.contains("\"count\" : 0"))
        #expect(body.contains("\"next_cursor\""))
    }

    @Test func `search_users requires a query`() async {
        let result = await provider().callTool("search_users", arguments: nil)
        #expect(result.isError == true)
        #expect(text(result).contains("query"))
    }

    @Test func `search_candidates matches a candidate in a test`() async {
        let result = await provider().callTool(
            "search_candidates", arguments: ["test_id": .string("t1"), "query": .string("ada")]
        )
        let body = text(result)
        #expect(result.isError != true)
        #expect(body.contains("Ada Lovelace"))
        #expect(body.contains("\"test_id\" : \"t1\""))
        #expect(body.contains("\"next_cursor\""))
    }

    @Test func `search_candidates requires a test_id`() async {
        let result = await provider().callTool("search_candidates", arguments: ["query": .string("ada")])
        #expect(result.isError == true)
        #expect(text(result).contains("test_id"))
    }

    // MARK: - Write tools (#73)

    @Test func `write tools are hidden while writes are off`() async {
        let names = await provider().tools().map(\.name)
        #expect(!names.contains("create_test"))
        #expect(!names.contains("delete_test"))
        // Read tools are still there.
        #expect(names.contains("list_tests"))
    }

    @Test func `a write tool is refused while writes are off`() async {
        let result = await provider().callTool("create_test", arguments: ["name": .string("Backend")])
        #expect(result.isError == true)
        #expect(text(result).contains("disabled"))
    }

    @Test func `write tools are advertised when writes are on`() async {
        let tools = await writeProvider().tools()
        let names = tools.map(\.name)
        #expect(names.contains("create_test"))
        #expect(names.contains("delete_test"))
        #expect(names.contains("invite_candidate"))
        #expect(names.contains("schedule_interview"))
        // The write tools are flagged not-read-only.
        let writeTools = tools.filter { HackerRankToolProvider.isWriteTool($0.name) }
        #expect(writeTools.allSatisfy { $0.annotations.readOnlyHint == false })
    }

    @Test func `create_test runs against the mock when writes are on`() async {
        let result = await writeProvider().callTool(
            "create_test",
            arguments: [
                "name": .string("Backend Screen"),
                "duration": .int(60),
                "role_ids": .array([.string("backend")]),
                "experience": .array([.string("Senior")])
            ]
        )
        let body = text(result)
        #expect(result.isError != true)
        #expect(body.contains("created_test"))
        #expect(body.contains("t-created"))
    }

    @Test func `create_test requires a name`() async {
        let result = await writeProvider().callTool("create_test", arguments: nil)
        #expect(result.isError == true)
        #expect(text(result).contains("name"))
    }

    @Test func `create_test rejects a whitespace-only name`() async {
        let result = await writeProvider().callTool("create_test", arguments: ["name": .string(" \n\t ")])
        #expect(result.isError == true)
        #expect(text(result).contains("name"))
    }

    @Test func `tool calls reject unknown argument names`() async {
        let result = await writeProvider().callTool(
            "invite_candidate",
            arguments: [
                "test_id": .string("t1"),
                "email": .string("candidate@example.com"),
                "send_emial": .bool(false)
            ]
        )

        #expect(result.isError == true)
        #expect(text(result).contains("send_emial"))
        #expect(text(result).contains("Unknown argument"))
    }

    @Test func `created resource IDs must be non-empty`() {
        #expect(HackerRankToolProvider.validatedCreatedID(nil) == nil)
        #expect(HackerRankToolProvider.validatedCreatedID(" \n") == nil)
        #expect(HackerRankToolProvider.validatedCreatedID(" test-1 ") == "test-1")
        #expect(HackerRankToolProvider.normalizedOptionalString(nil) == nil)
        #expect(HackerRankToolProvider.normalizedOptionalString(" \n") == nil)
        #expect(HackerRankToolProvider.normalizedOptionalString(" Pairing ") == "Pairing")
        #expect(HackerRankToolProvider.normalizedStringList(
            [" swift ", "Swift", "", "résumé", "resume"]
        ) == ["swift", "résumé"])
    }

    @Test func `remote created-resource URLs must use a web scheme`() {
        #expect(remoteWebURL(from: "https://example.com/interviews/1") != nil)
        #expect(remoteWebURL(from: "file:///tmp/interview") == nil)
    }

    @Test func `candidate report requires a usable web URL`() {
        #expect(HackerRankToolProvider.candidateReportURL(primary: nil, fallback: nil) == nil)
        #expect(HackerRankToolProvider.candidateReportURL(
            primary: "file:///tmp/report.pdf", fallback: "https://example.com/report.pdf"
        ) == "https://example.com/report.pdf")
        #expect(HackerRankToolProvider.candidateReportURL(
            primary: "https://example.com/primary.pdf", fallback: "https://example.com/fallback.pdf"
        ) == "https://example.com/primary.pdf")
    }

    @Test func `invite template response ids must be usable`() {
        #expect(HackerRankToolProvider.validatedCreatedID(nil) == nil)
        #expect(HackerRankToolProvider.validatedCreatedID(" \n") == nil)
        #expect(HackerRankToolProvider.validatedCreatedID(" template-1 ") == "template-1")
    }

    @Test func `interview template response ids must be positive`() {
        #expect(HackerRankToolProvider.validatedPositiveID(nil) == nil)
        #expect(HackerRankToolProvider.validatedPositiveID(0) == nil)
        #expect(HackerRankToolProvider.validatedPositiveID(-1) == nil)
        #expect(HackerRankToolProvider.validatedPositiveID(42) == 42)
    }

    @Test func `template writes reject deprecated sharing input`() async {
        let result = await writeProvider().callTool(
            "create_interview_template",
            arguments: ["name": .string("Interview"), "team_share": .int(1)]
        )
        #expect(result.isError == true)
        #expect(text(result).contains("team_share"))
    }

    @Test func `catalogue lists require usable resource ids`() {
        #expect(HackerRankToolProvider.allResourceIDsUsable(["test-1", " question-1 "]))
        #expect(!HackerRankToolProvider.allResourceIDsUsable(["test-1", " \n"]))
    }

    @Test func `organization lists require usable resource ids`() {
        #expect(HackerRankToolProvider.allResourceIDsUsable(["user-1", " team-1 "]))
        #expect(!HackerRankToolProvider.allResourceIDsUsable(["user-1", "\t"]))
    }

    @Test func `invite template lists omit addressless records`() throws {
        let missing = try JSONDecoder().decode(
            InviteTemplate.self, from: Data(#"{"name":"No ID"}"#.utf8)
        )
        let valid = try JSONDecoder().decode(
            InviteTemplate.self, from: Data(#"{"id":" template-1 ","name":"Ready"}"#.utf8)
        )
        #expect(HackerRankToolProvider.inviteTemplatePayload(missing) == nil)
        #expect(HackerRankToolProvider.inviteTemplatePayload(valid)?["id"] == "template-1")
    }

    @Test func `interview template lists omit addressless records`() throws {
        let missing = try JSONDecoder().decode(
            InterviewTemplate.self, from: Data(#"{"name":"No ID"}"#.utf8)
        )
        let zero = try JSONDecoder().decode(
            InterviewTemplate.self, from: Data(#"{"id":"0","name":"Zero"}"#.utf8)
        )
        let valid = try JSONDecoder().decode(
            InterviewTemplate.self, from: Data(#"{"id":"42","name":"Ready"}"#.utf8)
        )
        #expect(HackerRankToolProvider.interviewTemplatePayload(missing) == nil)
        #expect(HackerRankToolProvider.interviewTemplatePayload(zero) == nil)
        #expect(HackerRankToolProvider.interviewTemplatePayload(valid)?["id"] as? Int == 42)
    }

    @Test func `delete_test rejects a whitespace-only target`() async {
        let result = await writeProvider().callTool("delete_test", arguments: ["test_id": .string(" \n\t ")])
        #expect(result.isError == true)
        #expect(text(result).contains("test_id"))
    }

    @Test func `archive_test rejects a whitespace-only target`() async {
        let result = await writeProvider().callTool("archive_test", arguments: ["test_id": .string(" \n\t ")])
        #expect(result.isError == true)
        #expect(text(result).contains("test_id"))
    }

    @Test func `list_candidates rejects a whitespace-only test id`() async {
        let result = await provider().callTool("list_candidates", arguments: ["test_id": .string(" \n\t ")])
        #expect(result.isError == true)
        #expect(text(result).contains("test_id"))
    }

    @Test func `list_candidates rejects a whitespace-only cursor`() async {
        let result = await provider().callTool(
            "list_candidates",
            arguments: ["test_id": .string("test-1"), "cursor": .string(" \n\t ")]
        )
        #expect(result.isError == true)
        #expect(text(result).contains("cursor"))
    }

    @Test func `get_invite_template rejects a whitespace-only id`() async {
        let result = await provider().callTool(
            "get_invite_template", arguments: ["template_id": .string(" \n\t ")]
        )
        #expect(result.isError == true)
        #expect(text(result).contains("template_id"))
    }

    @Test func `get_interview_template rejects nonpositive ids`() async {
        for id in [0, -1] {
            let result = await provider().callTool(
                "get_interview_template", arguments: ["template_id": .int(id)]
            )
            #expect(result.isError == true)
            #expect(text(result).contains("template_id"))
        }
    }

    @Test func `candidate_report_pdf rejects blank target ids`() async {
        for key in ["test_id", "candidate_id"] {
            var arguments = ["test_id": Value.string("test-1"), "candidate_id": .string("candidate-1")]
            arguments[key] = .string(" \n")
            let result = await provider().callTool("candidate_report_pdf", arguments: arguments)
            #expect(result.isError == true)
            #expect(text(result).contains(key))
        }
    }

    @Test func `list_invite_templates validates and normalizes access`() async {
        let blank = await provider().callTool(
            "list_invite_templates", arguments: ["access": .string(" \n")]
        )
        let unsupported = await provider().callTool(
            "list_invite_templates", arguments: ["access": .string("team")]
        )
        #expect(blank.isError != true)
        #expect(unsupported.isError == true)
        #expect(text(unsupported).contains("access"))
    }

    @Test func `list_invite_templates supports pagination`() async {
        let page = await provider().callTool("list_invite_templates", arguments: nil)
        let blank = await provider().callTool(
            "list_invite_templates", arguments: ["cursor": .string(" \n")]
        )
        #expect(page.isError != true)
        #expect(text(page).contains("next_cursor"))
        #expect(blank.isError == true)
        #expect(text(blank).contains("cursor"))
    }

    @Test func `list_interview_templates supports pagination`() async {
        let page = await provider().callTool("list_interview_templates", arguments: nil)
        let blank = await provider().callTool(
            "list_interview_templates", arguments: ["cursor": .string(" \n")]
        )
        #expect(page.isError != true)
        #expect(text(page).contains("next_cursor"))
        #expect(blank.isError == true)
        #expect(text(blank).contains("cursor"))
    }

    @Test func `search_candidates rejects a whitespace-only test id`() async {
        let result = await provider().callTool(
            "search_candidates",
            arguments: ["test_id": .string(" \n\t "), "query": .string("Ada")]
        )
        #expect(result.isError == true)
        #expect(text(result).contains("test_id"))
    }

    @Test func `create_team rejects a whitespace-only name`() async {
        let result = await writeProvider().callTool("create_team", arguments: ["name": .string(" \n\t ")])
        #expect(result.isError == true)
        #expect(text(result).contains("name"))
    }

    @Test func `add_team_member rejects an invalid email`() async {
        let result = await writeProvider().callTool(
            "add_team_member",
            arguments: ["team_id": .string("team-1"), "email": .string("not-an-email")]
        )
        #expect(result.isError == true)
        #expect(text(result).contains("email"))
    }

    @Test func `create_user rejects an invalid email`() async {
        let result = await writeProvider().callTool(
            "create_user",
            arguments: [
                "email": .string("not-an-email"),
                "first_name": .string("Rhea"),
                "role": .string("recruiter"),
                "team_id": .string("team-1")
            ]
        )
        #expect(result.isError == true)
        #expect(text(result).contains("email"))
    }

    @Test func `create_user rejects an unsupported role`() async {
        let result = await writeProvider().callTool(
            "create_user",
            arguments: [
                "email": .string("rhea@example.com"),
                "first_name": .string("Rhea"),
                "role": .string("owner"),
                "team_id": .string("team-1")
            ]
        )
        #expect(result.isError == true)
        #expect(text(result).contains("role"))
    }

    @Test func `create_user rejects blank first names and team IDs`() async {
        let blankFirstName = await writeProvider().callTool(
            "create_user",
            arguments: [
                "email": .string("rhea@example.com"),
                "first_name": .string(" "),
                "role": .string("recruiter"),
                "team_id": .string("team-1")
            ]
        )
        let blankTeam = await writeProvider().callTool(
            "create_user",
            arguments: [
                "email": .string("rhea@example.com"),
                "first_name": .string("Rhea"),
                "role": .string("recruiter"),
                "team_id": .string("\n")
            ]
        )

        #expect(blankFirstName.isError == true)
        #expect(text(blankFirstName).contains("first_name"))
        #expect(blankTeam.isError == true)
        #expect(text(blankTeam).contains("team_id"))
    }

    @Test func `add_team_member rejects an unsupported role`() async {
        let result = await writeProvider().callTool(
            "add_team_member",
            arguments: [
                "team_id": .string("team-1"),
                "email": .string("member@example.com"),
                "role": .string("owner")
            ]
        )
        #expect(result.isError == true)
        #expect(text(result).contains("role"))
    }

    @Test func `remove_team_member rejects blank target IDs`() async {
        let blankTeam = await writeProvider().callTool(
            "remove_team_member",
            arguments: ["team_id": .string(" "), "user_id": .string("user-1")]
        )
        let blankUser = await writeProvider().callTool(
            "remove_team_member",
            arguments: ["team_id": .string("team-1"), "user_id": .string("\n")]
        )

        #expect(blankTeam.isError == true)
        #expect(text(blankTeam).contains("team_id"))
        #expect(blankUser.isError == true)
        #expect(text(blankUser).contains("user_id"))
    }

    @Test func `invite_candidate accepts richer invite options`() async {
        let result = await writeProvider().callTool(
            "invite_candidate",
            arguments: [
                "test_id": .string("t1"),
                "email": .string("new@example.com"),
                "additional_time": .int(15),
                "tags": .array([.string("onsite"), .string("backend")]),
                "email_subject": .string("Backend screen"),
                "email_message": .string("Please complete this screen."),
                "evaluator_email": .string("reviewer@example.com"),
                "ats_candidate_id": .string("cand-123"),
                "ats_requisition_id": .string("req-456")
            ]
        )
        let body = text(result)
        #expect(result.isError != true)
        #expect(body.contains("invited_candidate"))
        #expect(body.contains("invited@example.com"))
    }

    @Test func `invite_candidate rejects negative additional time`() async {
        let result = await writeProvider().callTool(
            "invite_candidate",
            arguments: [
                "test_id": .string("t1"),
                "email": .string("new@example.com"),
                "additional_time": .int(-1)
            ]
        )
        #expect(result.isError == true)
        #expect(text(result).contains("additional_time"))
    }

    @Test func `invite_candidate rejects an invalid tag array without writing`() async {
        let result = await writeProvider().callTool(
            "invite_candidate",
            arguments: [
                "test_id": .string("t1"),
                "email": .string("new@example.com"),
                "tags": .array([.string("onsite"), .int(7), .string("backend")])
            ]
        )

        #expect(result.isError == true)
        #expect(text(result).contains("tags"))
    }

    @Test func `invite_candidate rejects a malformed evaluator email`() async {
        let result = await writeProvider().callTool(
            "invite_candidate",
            arguments: [
                "test_id": .string("t1"),
                "email": .string("new@example.com"),
                "evaluator_email": .string("not-an-email")
            ]
        )

        #expect(result.isError == true)
        #expect(text(result).contains("evaluator_email"))
    }

    @Test func `invite_candidate rejects non-web redirect URLs`() async {
        for (field, value) in [("finish_url", "javascript:alert(1)"), ("result_url", "not a URL")] {
            let result = await writeProvider().callTool(
                "invite_candidate",
                arguments: [
                    "test_id": .string("t1"),
                    "email": .string("new@example.com"),
                    field: .string(value)
                ]
            )

            #expect(result.isError == true)
            #expect(text(result).contains(field))
        }
    }

    @Test func `invite_candidate rejects a reversed validity window`() async {
        let result = await writeProvider().callTool(
            "invite_candidate",
            arguments: [
                "test_id": .string("t1"),
                "email": .string("new@example.com"),
                "valid_from": .string("2026-08-02T12:00:00Z"),
                "valid_until": .string("2026-08-01T12:00:00Z")
            ]
        )

        #expect(result.isError == true)
        #expect(text(result).contains("valid_until"))
        #expect(text(result).contains("valid_from"))
    }

    @Test func `invite_candidate rejects malformed validity timestamps`() async {
        for field in ["valid_from", "valid_until"] {
            let result = await writeProvider().callTool(
                "invite_candidate",
                arguments: [
                    "test_id": .string("t1"),
                    "email": .string("new@example.com"),
                    field: .string("tomorrow afternoon")
                ]
            )

            #expect(result.isError == true)
            #expect(text(result).localizedCaseInsensitiveContains(
                field == "valid_from" ? "Valid from" : "Valid until"
            ))
        }
    }

    @Test func `invite_candidate rejects blank and malformed candidate emails`() async {
        for email in [" \n", "not-an-email"] {
            let result = await writeProvider().callTool(
                "invite_candidate",
                arguments: ["test_id": .string("t1"), "email": .string(email)]
            )

            #expect(result.isError == true)
            #expect(text(result).contains("email"))
        }
    }

    @Test func `update_test rejects blank identifiers and names`() async {
        for arguments: [String: Value] in [
            ["test_id": .string(" "), "name": .string("Renamed")],
            ["test_id": .string("test-1"), "name": .string("\n")]
        ] {
            let result = await writeProvider().callTool("update_test", arguments: arguments)
            #expect(result.isError == true)
        }
    }

    @Test func `writes reject invalid assessment settings`() async {
        let badDuration = await writeProvider().callTool(
            "create_test",
            arguments: ["name": .string("Screen"), "duration": .int(0)]
        )
        let badWindow = await writeProvider().callTool(
            "update_test",
            arguments: [
                "test_id": .string("test-1"),
                "name": .string("Screen"),
                "start_time": .string("2026-08-02T09:00:00Z"),
                "end_time": .string("2026-08-01T09:00:00Z")
            ]
        )

        #expect(badDuration.isError == true)
        #expect(text(badDuration).contains("duration"))
        #expect(badWindow.isError == true)
        #expect(text(badWindow).contains("End time"))
    }

    @Test func `invite_candidate rejects a blank test id`() async {
        let result = await writeProvider().callTool(
            "invite_candidate",
            arguments: ["test_id": .string(" \n"), "email": .string("new@example.com")]
        )
        #expect(result.isError == true)
        #expect(text(result).contains("test_id"))
    }

    @Test func `delete_candidate_report rejects blank target ids`() async {
        let blankTest = await writeProvider().callTool(
            "delete_candidate_report",
            arguments: ["test_id": .string(" "), "candidate_id": .string("candidate-1")]
        )
        let blankCandidate = await writeProvider().callTool(
            "delete_candidate_report",
            arguments: ["test_id": .string("test-1"), "candidate_id": .string("\n")]
        )
        #expect(blankTest.isError == true)
        #expect(text(blankTest).contains("test_id"))
        #expect(blankCandidate.isError == true)
        #expect(text(blankCandidate).contains("candidate_id"))
    }

    @Test func `cancel_candidate_invite rejects blank target ids`() async {
        let blankTest = await writeProvider().callTool(
            "cancel_candidate_invite",
            arguments: ["test_id": .string(" "), "candidate_id": .string("candidate-1")]
        )
        let blankCandidate = await writeProvider().callTool(
            "cancel_candidate_invite",
            arguments: ["test_id": .string("test-1"), "candidate_id": .string("\n")]
        )
        #expect(blankTest.isError == true)
        #expect(text(blankTest).contains("test_id"))
        #expect(blankCandidate.isError == true)
        #expect(text(blankCandidate).contains("candidate_id"))
    }

    @Test func `update_candidate rejects malformed callback URLs`() async {
        let badFinish = await writeProvider().callTool(
            "update_candidate",
            arguments: [
                "test_id": .string("test-1"), "candidate_id": .string("candidate-1"),
                "test_finish_url": .string("file:///tmp/done")
            ]
        )
        let badResult = await writeProvider().callTool(
            "update_candidate",
            arguments: [
                "test_id": .string("test-1"), "candidate_id": .string("candidate-1"),
                "test_result_url": .string("not a URL")
            ]
        )
        #expect(badFinish.isError == true)
        #expect(text(badFinish).contains("test_finish_url"))
        #expect(badResult.isError == true)
        #expect(text(badResult).contains("test_result_url"))
    }

    @Test func `update_candidate rejects a malformed evaluator email`() async {
        let result = await writeProvider().callTool(
            "update_candidate",
            arguments: [
                "test_id": .string("test-1"), "candidate_id": .string("candidate-1"),
                "evaluator_email": .string("not-an-email")
            ]
        )
        #expect(result.isError == true)
        #expect(text(result).contains("evaluator_email"))
    }

    @Test func `update_candidate rejects malformed invite timestamps`() async {
        let badFrom = await writeProvider().callTool(
            "update_candidate",
            arguments: [
                "test_id": .string("test-1"), "candidate_id": .string("candidate-1"),
                "invite_valid_from": .string("tomorrowish")
            ]
        )
        let badTo = await writeProvider().callTool(
            "update_candidate",
            arguments: [
                "test_id": .string("test-1"), "candidate_id": .string("candidate-1"),
                "invite_valid_to": .string("eventually")
            ]
        )
        #expect(badFrom.isError == true)
        #expect(text(badFrom).contains("invite_valid_from"))
        #expect(badTo.isError == true)
        #expect(text(badTo).contains("invite_valid_to"))
    }

    @Test func `update_candidate rejects an inverted invite window`() async {
        let result = await writeProvider().callTool(
            "update_candidate",
            arguments: [
                "test_id": .string("test-1"), "candidate_id": .string("candidate-1"),
                "invite_valid_from": .string("2030-07-02T14:00:00Z"),
                "invite_valid_to": .string("2030-07-01T14:00:00Z")
            ]
        )
        #expect(result.isError == true)
        #expect(text(result).contains("later"))
    }

    @Test func `update_candidate rejects a zero-length invite window`() async {
        let result = await writeProvider().callTool(
            "update_candidate",
            arguments: [
                "test_id": .string("test-1"), "candidate_id": .string("candidate-1"),
                "invite_valid_from": .string("2030-07-02T14:00:00Z"),
                "invite_valid_to": .string("2030-07-02T14:00:00Z")
            ]
        )
        #expect(result.isError == true)
        #expect(text(result).contains("later"))
    }

    @Test func `update_candidate requires at least one changed field`() async {
        let result = await writeProvider().callTool(
            "update_candidate",
            arguments: ["test_id": .string("test-1"), "candidate_id": .string("candidate-1")]
        )
        #expect(result.isError == true)
        #expect(text(result).contains("At least one"))
        #expect(!HackerRankToolProvider.hasCandidateUpdate(["full_name": .string(" \n")]))
        #expect(HackerRankToolProvider.hasCandidateUpdate(["accept_result_updates": .bool(false)]))
    }

    @Test func `update_candidate accepts an empty tag list as a clear`() async {
        let result = await writeProvider().callTool(
            "update_candidate",
            arguments: [
                "test_id": .string("t1"),
                "candidate_id": .string("candidate-1"),
                "tags": .array([])
            ]
        )
        #expect(result.isError != true)
    }

    @Test func `update_candidate rejects unsupported ATS states`() async {
        for state in [-1, 23] {
            let result = await writeProvider().callTool(
                "update_candidate",
                arguments: [
                    "test_id": .string("t1"),
                    "candidate_id": .string("candidate-1"),
                    "ats_state": .int(state)
                ]
            )
            #expect(result.isError == true)
            #expect(text(result).contains("ats_state"))
        }
    }

    @Test func `update_candidate rejects malformed tag elements`() async {
        let result = await writeProvider().callTool(
            "update_candidate",
            arguments: [
                "test_id": .string("t1"),
                "candidate_id": .string("candidate-1"),
                "tags": .array([.string("priority"), .int(7)])
            ]
        )
        #expect(result.isError == true)
        #expect(text(result).contains("tags"))
    }

    @Test func `update_candidate rejects blank target ids`() async {
        let blankTest = await writeProvider().callTool(
            "update_candidate",
            arguments: [
                "test_id": .string(" "), "candidate_id": .string("candidate-1"),
                "full_name": .string("Ada")
            ]
        )
        let blankCandidate = await writeProvider().callTool(
            "update_candidate",
            arguments: [
                "test_id": .string("test-1"), "candidate_id": .string("\n"),
                "full_name": .string("Ada")
            ]
        )
        #expect(blankTest.isError == true)
        #expect(text(blankTest).contains("test_id"))
        #expect(blankCandidate.isError == true)
        #expect(text(blankCandidate).contains("candidate_id"))
    }

    @Test func `create_ats_codescreen_invite rejects malformed email`() async {
        let result = await writeProvider().callTool(
            "create_ats_codescreen_invite",
            arguments: [
                "test_id": .string("test-1"), "requisition_id": .string("req-1"),
                "candidate_id": .string("candidate-1"), "email": .string("not-an-email")
            ]
        )
        #expect(result.isError == true)
        #expect(text(result).contains("email"))
    }

    @Test func `create_ats_codescreen_invite rejects blank target ids`() async {
        for key in ["test_id", "requisition_id", "candidate_id"] {
            var arguments: [String: Value] = [
                "test_id": .string("test-1"), "requisition_id": .string("req-1"),
                "candidate_id": .string("candidate-1"), "email": .string("ada@example.com")
            ]
            arguments[key] = .string(" \n")
            let result = await writeProvider().callTool("create_ats_codescreen_invite", arguments: arguments)
            #expect(result.isError == true)
            #expect(text(result).contains(key))
        }
    }

    @Test func `create_ats_codepair_invite rejects a blank title`() async {
        let result = await writeProvider().callTool(
            "create_ats_codepair_invite",
            arguments: [
                "title": .string(" \n"), "requisition_id": .string("req-1"),
                "candidate_id": .string("candidate-1")
            ]
        )
        #expect(result.isError == true)
        #expect(text(result).contains("title"))
    }

    @Test func `create_ats_codepair_invite rejects blank ATS ids`() async {
        for key in ["requisition_id", "candidate_id"] {
            var arguments: [String: Value] = [
                "title": .string("Pairing"), "requisition_id": .string("req-1"),
                "candidate_id": .string("candidate-1")
            ]
            arguments[key] = .string(" \n")
            let result = await writeProvider().callTool("create_ats_codepair_invite", arguments: arguments)
            #expect(result.isError == true)
            #expect(text(result).contains(key))
        }
    }

    @Test func `interview template writes require write opt in`() async {
        for name in ["create_interview_template", "update_interview_template", "delete_interview_template"] {
            let result = await provider().callTool(name, arguments: nil)
            #expect(result.isError == true)
            #expect(text(result).contains("disabled"))
        }
    }

    @Test func `create_interview_template rejects a blank name`() async {
        let result = await writeProvider().callTool(
            "create_interview_template",
            arguments: ["name": .string(" \n")]
        )
        #expect(result.isError == true)
        #expect(text(result).contains("name"))
    }

    @Test func `update_interview_template requires a positive id and a change`() async {
        let invalidID = await writeProvider().callTool(
            "update_interview_template",
            arguments: ["template_id": .int(0), "name": .string("Pairing")]
        )
        let noChange = await writeProvider().callTool(
            "update_interview_template",
            arguments: ["template_id": .int(1)]
        )
        #expect(invalidID.isError == true)
        #expect(text(invalidID).contains("greater than zero"))
        #expect(noChange.isError == true)
        #expect(text(noChange).contains("At least one"))
    }

    @Test func `update_interview_template accepts explicit name clears`() async {
        let result = await writeProvider().callTool(
            "update_interview_template",
            arguments: ["template_id": .int(1), "name": .string("  \n")]
        )
        #expect(result.isError == true)
        #expect(text(result).contains("name"))
    }

    @Test func `delete_interview_template requires a positive id`() async {
        let result = await writeProvider().callTool(
            "delete_interview_template",
            arguments: ["template_id": .int(-1)]
        )
        #expect(result.isError == true)
        #expect(text(result).contains("greater than zero"))
    }

    @Test func `delete_interview rejects a blank target id`() async {
        let result = await writeProvider().callTool(
            "delete_interview", arguments: ["interview_id": .string(" \n")]
        )
        #expect(result.isError == true)
        #expect(text(result).contains("interview_id"))
    }

    @Test func `add_team_member_by_user_id rejects blank target ids`() async {
        for key in ["team_id", "user_id"] {
            var arguments: [String: Value] = [
                "team_id": .string("team-1"), "user_id": .string("user-1")
            ]
            arguments[key] = .string(" \n")
            let result = await writeProvider().callTool("add_team_member_by_user_id", arguments: arguments)
            #expect(result.isError == true)
            #expect(text(result).contains(key))
        }
    }

    @Test func `add_team_member rejects a blank team id`() async {
        let result = await writeProvider().callTool(
            "add_team_member",
            arguments: ["team_id": .string(" \n"), "email": .string("ada@example.com")]
        )
        #expect(result.isError == true)
        #expect(text(result).contains("team_id"))
    }

    @Test func `delete_team rejects a blank target id`() async {
        let result = await writeProvider().callTool("delete_team", arguments: ["team_id": .string(" \n")])
        #expect(result.isError == true)
        #expect(text(result).contains("team_id"))
    }

    @Test func `lock_user rejects a blank target id`() async {
        let result = await writeProvider().callTool("lock_user", arguments: ["user_id": .string(" \n")])
        #expect(result.isError == true)
        #expect(text(result).contains("user_id"))
    }

    @Test func `update_user rejects out-of-range permission levels`() async {
        for value in [-1, 4, 999] {
            let result = await writeProvider().callTool(
                "update_user",
                arguments: ["user_id": .string("user-1"), "questions_permission": .int(value)]
            )
            #expect(result.isError == true)
            #expect(text(result).contains("questions_permission"))
        }
        #expect(HackerRankToolProvider.invalidUserPermissionKey(
            ["shared_candidates_permission": .int(3)]
        ) == nil)
    }

    @Test func `update_user rejects unsupported roles`() async {
        let result = await writeProvider().callTool(
            "update_user",
            arguments: ["user_id": .string("user-1"), "role": .string("owner")]
        )
        #expect(result.isError == true)
        #expect(text(result).contains("role"))
    }

    @Test func `update_user requires at least one changed field`() async {
        let result = await writeProvider().callTool(
            "update_user", arguments: ["user_id": .string("user-1")]
        )
        #expect(result.isError == true)
        #expect(text(result).contains("At least one"))
        #expect(!HackerRankToolProvider.hasUserUpdate(["first_name": .string(" ")]))
        #expect(HackerRankToolProvider.hasUserUpdate(["company_admin": .bool(false)]))
    }

    @Test func `update_user accepts explicit optional text clears`() async {
        for key in ["last_name", "country", "phone"] {
            let result = await writeProvider().callTool(
                "update_user",
                arguments: ["user_id": .string("user-1"), key: .string("  \n")]
            )
            #expect(result.isError != true)
        }
    }

    @Test func `update_user rejects a blank target id`() async {
        let result = await writeProvider().callTool(
            "update_user",
            arguments: ["user_id": .string(" \n"), "first_name": .string("Ada")]
        )
        #expect(result.isError == true)
        #expect(text(result).contains("user_id"))
    }

    @Test func `delete_all_testcases rejects a blank question id`() async {
        let result = await writeProvider().callTool(
            "delete_all_testcases", arguments: ["question_id": .string(" \n")]
        )
        #expect(result.isError == true)
        #expect(text(result).contains("question_id"))
    }

    @Test func `delete_testcase rejects blank target ids`() async {
        for key in ["question_id", "testcase_id"] {
            var arguments: [String: Value] = [
                "question_id": .string("question-1"), "testcase_id": .string("case-1")
            ]
            arguments[key] = .string(" \n")
            let result = await writeProvider().callTool("delete_testcase", arguments: arguments)
            #expect(result.isError == true)
            #expect(text(result).contains(key))
        }
    }

    @Test func `delete_question rejects a blank target id`() async {
        let result = await writeProvider().callTool(
            "delete_question", arguments: ["question_id": .string(" \n")]
        )
        #expect(result.isError == true)
        #expect(text(result).contains("question_id"))
    }

    @Test func `question system prompts allow explicit clears and reject invalid values`() async {
        #expect(HackerRankToolProvider.hasQuestionUpdate(["custom_system_prompt": .string("")]))
        let cleared = await writeProvider().callTool(
            "update_question", arguments: ["question_id": .string("q1"), "type": .string("fullstack"), "custom_system_prompt": .string("")]
        )
        #expect(cleared.isError != true)
        for value in [Value.int(1), .string(String(repeating: "x", count: 15001))] {
            let result = await writeProvider().callTool(
                "update_question", arguments: ["question_id": .string("q1"), "custom_system_prompt": value]
            )
            #expect(result.isError == true)
        }
    }

    @Test func `question writes reject missing create requirements`() async {
        let created = await writeProvider().callTool(
            "create_question",
            arguments: ["name": .string("Sum"), "type": .string("code")]
        )
        #expect(created.isError == true)
        #expect(text(created).contains("problem_statement"))
    }

    @Test func `question writes reject negative recommended durations`() async {
        let created = await writeProvider().callTool(
            "create_question",
            arguments: [
                "name": .string("Sum"), "type": .string("code"),
                "problem_statement": .string("Return two indices."),
                "recommended_duration": .int(-1)
            ]
        )
        let updated = await writeProvider().callTool(
            "update_question",
            arguments: ["question_id": .string("question-1"), "recommended_duration": .int(-1)]
        )
        #expect(created.isError == true)
        #expect(text(created).contains("recommended_duration"))
        #expect(updated.isError == true)
        #expect(text(updated).contains("recommended_duration"))
    }

    @Test func `question writes reject unsupported lifecycle statuses`() async {
        let update = await writeProvider().callTool(
            "update_question",
            arguments: ["question_id": .string("question-1"), "status": .string("draft")]
        )
        #expect(update.isError == true)
        #expect(text(update).contains("status"))
    }

    @Test func `question writes reject malformed list elements`() async {
        for key in ["languages", "tags"] {
            let result = await writeProvider().callTool(
                "update_question",
                arguments: [
                    "question_id": .string("question-1"),
                    key: .array([.string("valid"), .bool(true)])
                ]
            )
            #expect(result.isError == true)
            #expect(text(result).contains(key))
        }
    }

    @Test func `question update results fall back from blank response ids`() {
        #expect(HackerRankToolProvider.validatedResultID(nil, fallback: "question-1") == "question-1")
        #expect(HackerRankToolProvider.validatedResultID(" \n", fallback: "question-1") == "question-1")
        #expect(HackerRankToolProvider.validatedResultID(
            " question-2 ", fallback: "question-1"
        ) == "question-2")
    }

    @Test func `update results fall back from blank response ids`() {
        for target in ["candidate-1", "user-1", "team-1"] {
            #expect(HackerRankToolProvider.validatedResultID("", fallback: target) == target)
            #expect(HackerRankToolProvider.validatedResultID(" \n", fallback: target) == target)
        }
    }

    @Test func `interview template writes enforce text limits`() async {
        let create = await writeProvider().callTool(
            "create_interview_template",
            arguments: ["name": .string(String(repeating: "n", count: 256))]
        )
        let update = await writeProvider().callTool(
            "update_interview_template",
            arguments: [
                "template_id": .int(1),
                "name": .string(String(repeating: "d", count: 256))
            ]
        )
        for result in [create, update] {
            #expect(result.isError == true)
            #expect(text(result).contains("at most"))
        }
    }

    @Test func `update_candidate enforces invite name and tag limits`() async {
        let longName = await writeProvider().callTool(
            "update_candidate",
            arguments: [
                "test_id": .string("test-1"), "candidate_id": .string("candidate-1"),
                "full_name": .string(String(repeating: "n", count: 256))
            ]
        )
        let longTag = await writeProvider().callTool(
            "update_candidate",
            arguments: [
                "test_id": .string("test-1"), "candidate_id": .string("candidate-1"),
                "tags": .array([.string(String(repeating: "t", count: 101))])
            ]
        )
        for result in [longName, longTag] {
            #expect(result.isError == true)
            #expect(text(result).contains("at most") || text(result).contains("exceeds"))
        }
    }

    @Test func `update_user enforces shared name limits`() async {
        for key in ["first_name", "last_name"] {
            let result = await writeProvider().callTool(
                "update_user",
                arguments: [
                    "user_id": .string("user-1"),
                    key: .string(String(repeating: "n", count: 256))
                ]
            )
            #expect(result.isError == true)
            #expect(text(result).contains("at most"))
        }
    }

    @Test func `update_question rejects unsupported types`() async {
        let result = await writeProvider().callTool(
            "update_question",
            arguments: ["question_id": .string("question-1"), "type": .string("essay")]
        )
        #expect(result.isError == true)
        #expect(text(result).contains("type"))
    }

    @Test func `create_question rejects unsupported types`() async {
        let result = await writeProvider().callTool(
            "create_question",
            arguments: ["name": .string("Sum"), "type": .string("essay")]
        )
        #expect(result.isError == true)
        #expect(text(result).contains("type"))
    }

    @Test func `create_question rejects a blank name`() async {
        let result = await writeProvider().callTool(
            "create_question",
            arguments: ["name": .string(" \n"), "type": .string("code")]
        )
        #expect(result.isError == true)
        #expect(text(result).contains("name"))
    }

    @Test func `update_question requires at least one changed field`() async {
        let result = await writeProvider().callTool(
            "update_question", arguments: ["question_id": .string("question-1")]
        )
        #expect(result.isError == true)
        #expect(text(result).contains("At least one"))
        #expect(HackerRankToolProvider.hasQuestionUpdate(["tags": .array([.string("arrays")])]))
    }

    @Test func `update_question rejects a blank target id`() async {
        let result = await writeProvider().callTool(
            "update_question",
            arguments: ["question_id": .string(" \n"), "name": .string("Sum")]
        )
        #expect(result.isError == true)
        #expect(text(result).contains("question_id"))
    }

    @Test func `update_question rejects a blank replacement name`() async {
        let result = await writeProvider().callTool(
            "update_question",
            arguments: ["question_id": .string("question-1"), "name": .string(" \n")]
        )
        #expect(result.isError == true)
        #expect(text(result).contains("name"))
    }

    @Test func `update_team rejects an unsupported invite role`() async {
        let result = await writeProvider().callTool(
            "update_team",
            arguments: ["team_id": .string("team-1"), "invite_as": .string("superuser")]
        )
        #expect(result.isError == true)
        #expect(text(result).contains("invite_as"))
    }

    @Test func `update_team rejects negative seat caps`() async {
        for key in ["recruiter_cap", "developer_cap"] {
            let result = await writeProvider().callTool(
                "update_team",
                arguments: ["team_id": .string("team-1"), key: .int(-1)]
            )
            #expect(result.isError == true)
            #expect(text(result).contains(key))
        }
    }

    @Test func `update_team rejects a blank replacement name`() async {
        let result = await writeProvider().callTool(
            "update_team",
            arguments: ["team_id": .string("team-1"), "name": .string(" \n")]
        )
        #expect(result.isError == true)
        #expect(text(result).contains("name"))
    }

    @Test func `update_team requires at least one changed field`() async {
        let result = await writeProvider().callTool(
            "update_team", arguments: ["team_id": .string("team-1")]
        )
        #expect(result.isError == true)
        #expect(text(result).contains("At least one"))
    }

    @Test func `update_team accepts empty collections as clears`() async {
        for key in ["locations", "departments"] {
            let result = await writeProvider().callTool(
                "update_team",
                arguments: ["team_id": .string("team-1"), key: .array([])]
            )
            #expect(result.isError != true)
        }
    }

    @Test func `update_team rejects malformed collection elements`() async {
        for key in ["locations", "departments"] {
            let result = await writeProvider().callTool(
                "update_team",
                arguments: [
                    "team_id": .string("team-1"),
                    key: .array([.string("London"), .int(7)])
                ]
            )
            #expect(result.isError == true)
            #expect(text(result).contains(key))
        }
    }

    @Test func `update_team rejects a blank target id`() async {
        let result = await writeProvider().callTool(
            "update_team",
            arguments: ["team_id": .string(" \n"), "name": .string("Backend")]
        )
        #expect(result.isError == true)
        #expect(text(result).contains("team_id"))
    }

    @Test func `invite_candidate rejects additional time beyond the product limit`() async {
        let result = await writeProvider().callTool(
            "invite_candidate",
            arguments: [
                "test_id": .string("t1"),
                "email": .string("new@example.com"),
                "additional_time": .int(1441)
            ]
        )
        #expect(result.isError == true)
        #expect(text(result).contains("1,440"))
    }

    @Test func `schedule_interview rejects a non-ISO-8601 start time`() async {
        let result = await writeProvider().callTool(
            "schedule_interview", arguments: ["title": .string("Pairing"), "from": .string("next tuesday")]
        )
        #expect(result.isError == true)
        #expect(text(result).contains("ISO-8601"))
    }

    @Test func `schedule_interview accepts fractional seconds`() async {
        let result = await writeProvider().callTool(
            "schedule_interview",
            arguments: [
                "title": .string("Pairing"),
                "from": .string("2099-07-01T14:00:00.123Z")
            ]
        )

        #expect(result.isError != true)
    }

    @Test func `schedule_interview rejects a blank title`() async {
        let result = await writeProvider().callTool(
            "schedule_interview",
            arguments: ["title": .string(" \n"), "from": .string("2030-07-01T14:00:00Z")]
        )
        #expect(result.isError == true)
        #expect(text(result).contains("title"))
    }

    @Test func `schedule_interview rejects a start time in the past`() async {
        let result = await writeProvider().callTool(
            "schedule_interview",
            arguments: ["title": .string("Pairing"), "from": .string("2000-01-01T00:00:00Z")]
        )
        #expect(result.isError == true)
        #expect(text(result).contains("future"))
    }

    @Test func `schedule_interview rejects a malformed candidate email`() async {
        let result = await writeProvider().callTool(
            "schedule_interview",
            arguments: [
                "title": .string("Pairing"),
                "from": .string("2030-07-01T14:00:00Z"),
                "candidate_email": .string("not-an-email")
            ]
        )
        #expect(result.isError == true)
        #expect(text(result).contains("candidate_email"))
    }
}

// swiftlint:enable file_length type_body_length

@MainActor
private final class EmbeddingTestStore {
    let accounts: [HackerRankMCPAccount]
    var showAllAccounts = false
    init(accounts: [HackerRankMCPAccount]) {
        self.accounts = accounts
    }

    var snapshot: HackerRankMCPContext {
        HackerRankMCPContext(accounts: accounts, currentAccountID: accounts.first?.id, isMergedView: showAllAccounts)
    }
}

private func embeddedProvider(
    allowWrites: Bool = false,
    makeStore: @escaping @MainActor @Sendable () -> EmbeddingTestStore
) -> HackerRankToolProvider {
    HackerRankToolProvider(
        allowWrites: allowWrites,
        context: { makeStore().snapshot },
        makeClient: { account in
            await MainActor.run { HackerRankClient.mock(key: account.id.uuidString) }
        }
    )
}
