import Foundation
import MCP


@main
struct UnixManualServer {

    static func main() async throws {
        let server = createServer()
        await registerToolListHandler(server)
        await registerToolCallHandler(server)
        try await startServer(server)
    }

    // MARK: - Server Setup

    static func createServer() -> Server {
        return Server(
            name: "mcp-unix-manual",
            version: "1.0.0",
            capabilities: .init(
                tools: .init(listChanged: true)
            )
        )
    }

    // MARK: - Tool Registration

    static func registerToolListHandler(_ server: Server) async {
        await server.withMethodHandler(ListTools.self) { _ in
            let tools = createAvailableTools()
            return .init(tools: tools)
        }
    }

    static func createAvailableTools() -> [Tool] {
        return [
            Tool(
                name: "read_manpage",
                description: "Read a Unix manual page for a given command",
                inputSchema: .object([
                    "type": .string("object"),
                    "properties": .object([
                        "command": .object([
                            "type": .string("string"),
                            "description": .string("The command name to look up (e.g. ls, grep, curl)")
                        ]),
                        "section": .object([
                            "type": .string("string"),
                            "description": .string("Optional manual section number (1-9)")
                        ])
                    ]),
                    "required": .array([.string("command")])
                ])
            ),
            Tool(
                name: "search_manpages",
                description: "Search manual pages by keyword using apropos",
                inputSchema: .object([
                    "type": .string("object"),
                    "properties": .object([
                        "query": .object([
                            "type": .string("string"),
                            "description": .string("The search keyword or phrase")
                        ])
                    ]),
                    "required": .array([.string("query")])
                ])
            ),
            Tool(
                name: "list_man_sections",
                description: "List all standard Unix manual page sections with descriptions",
                inputSchema: .object([
                    "type": .string("object")
                ])
            )
        ]
    }

    // MARK: - Tool Call Handler

    static func registerToolCallHandler(_ server: Server) async {
        await server.withMethodHandler(CallTool.self) { params in
            switch params.name {
            case "read_manpage":
                return await executeReadManpage(params: params)
            case "search_manpages":
                return await executeSearchManpages(params: params)
            case "list_man_sections":
                return executeListManSections()
            default:
                return .init(
                    content: [.text("Unknown tool: \(params.name)")],
                    isError: true
                )
            }
        }
    }

    // MARK: - Tool Implementations

    static func executeReadManpage(params: CallTool.Parameters) async -> CallTool.Result {
        guard let args = params.arguments,
              case .string(let command) = args["command"] else {
            return .init(
                content: [.text("Missing required parameter: command")],
                isError: true
            )
        }

        guard isValidInput(command) else {
            return .init(
                content: [.text("Invalid command name. Only alphanumeric characters, dots, hyphens, and underscores are allowed.")],
                isError: true
            )
        }

        var arguments = [String]()
        if let sectionValue = args["section"], case .string(let section) = sectionValue {
            guard isValidInput(section) else {
                return .init(
                    content: [.text("Invalid section. Only alphanumeric characters, dots, hyphens, and underscores are allowed.")],
                    isError: true
                )
            }
            arguments.append(section)
        }
        arguments.append(command)

        // Run man and pipe through col -bx to strip formatting
        return await runCommand(
            executable: "/bin/sh",
            arguments: ["-c", "/usr/bin/man \(arguments.map { shellEscape($0) }.joined(separator: " ")) 2>&1 | /usr/bin/col -bx"],
            errorMessage: "Failed to read manual page for '\(command)'"
        )
    }

    static func executeSearchManpages(params: CallTool.Parameters) async -> CallTool.Result {
        guard let args = params.arguments,
              case .string(let query) = args["query"] else {
            return .init(
                content: [.text("Missing required parameter: query")],
                isError: true
            )
        }

        guard isValidInput(query) else {
            return .init(
                content: [.text("Invalid query. Only alphanumeric characters, dots, hyphens, and underscores are allowed.")],
                isError: true
            )
        }

        return await runCommand(
            executable: "/usr/bin/apropos",
            arguments: [query],
            errorMessage: "Failed to search manual pages for '\(query)'"
        )
    }

    static func executeListManSections() -> CallTool.Result {
        let sections = """
        Unix Manual Page Sections:

        1  User Commands        - General commands and utilities
        2  System Calls         - Kernel system call interfaces
        3  Library Functions    - C library functions and APIs
        4  Special Files        - Device files and special filesystem entries
        5  File Formats         - Configuration file formats and conventions
        6  Games                - Games and amusements
        7  Miscellaneous        - Overviews, conventions, and miscellany
        8  System Administration - System management commands (root/sudo)
        9  Kernel Routines      - Kernel developer documentation
        """

        return .init(
            content: [.text(sections.trimmingCharacters(in: .whitespacesAndNewlines))],
            isError: false
        )
    }

    // MARK: - Helpers

    static func runCommand(executable: String, arguments: [String], errorMessage: String) async -> CallTool.Result {
        #if os(macOS)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe

        do {
            try process.run()
            process.waitUntilExit()

            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            if let output = String(data: data, encoding: .utf8) {
                return .init(
                    content: [.text(output.trimmingCharacters(in: .whitespacesAndNewlines))],
                    isError: false
                )
            } else {
                return .init(
                    content: [.text("Failed to decode output")],
                    isError: true
                )
            }
        } catch {
            return .init(
                content: [.text("\(errorMessage): \(error.localizedDescription)")],
                isError: true
            )
        }
        #else
        return .init(
            content: [.text("Unix manual tools are only available on macOS")],
            isError: true
        )
        #endif
    }

    static func isValidInput(_ input: String) -> Bool {
        let pattern = "^[a-zA-Z0-9._-]+$"
        return input.range(of: pattern, options: .regularExpression) != nil
    }

    static func shellEscape(_ input: String) -> String {
        return "'" + input.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    // MARK: - Server Lifecycle

    static func startServer(_ server: Server) async throws {
        let transport = StdioTransport()
        do {
            try await server.start(transport: transport)
        } catch {
            fputs("Server failed: \(error)\n", stderr)
            throw error
        }

        // Keep the server running indefinitely
        while true {
            try await Task.sleep(nanoseconds: 1_000_000_000)
        }
    }
}
