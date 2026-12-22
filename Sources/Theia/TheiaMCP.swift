import Foundation
import Network

/// Lokaler MCP-Server. Claude Code und andere Clients rufen dieselben Werkzeuge auf wie die Suche.
/// Lauscht nur auf 127.0.0.1, damit nichts von außen drankommt.
@MainActor
final class TheiaMCP {
    static let port: UInt16 = 17321
    static var url: String { "http://127.0.0.1:\(port)/mcp" }

    private let tools: TheiaTools
    /// Daten fürs Widget auf dem Schreibtisch, liefert `GET /widget`.
    var widgetFeed: (() async -> [String: Any])?
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "theia.mcp")

    init(tools: TheiaTools) {
        self.tools = tools
    }

    func start() {
        do {
            let params = NWParameters.tcp
            params.requiredInterfaceType = .loopback
            let listener = try NWListener(using: params, on: NWEndpoint.Port(rawValue: Self.port)!)
            listener.newConnectionHandler = { [weak self] connection in
                Task { @MainActor in self?.accept(connection) }
            }
            listener.start(queue: queue)
            self.listener = listener
        } catch {
            NSLog("Theia-MCP startet nicht: \(error.localizedDescription)")
        }
    }

    private func accept(_ connection: NWConnection) {
        connection.start(queue: queue)
        receive(connection, buffer: Data())
    }

    private func receive(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, done, _ in
            var next = buffer
            if let data { next.append(data) }
            if let request = HTTPRequest.parse(next) {
                Task { @MainActor in
                    let response = await self?.handle(request) ?? HTTPResponse(status: 500, body: "MCP fehlt")
                    connection.send(content: response.data, completion: .contentProcessed { _ in connection.cancel() })
                }
            } else if done {
                connection.cancel()
            } else {
                Task { @MainActor in self?.receive(connection, buffer: next) }
            }
        }
    }

    /// JSON-RPC: initialize, tools/list, tools/call. notifications/initialized braucht keine Antwort.
    private func handle(_ request: HTTPRequest) async -> HTTPResponse {
        if request.method == "GET", request.path.hasPrefix("/widget") {
            return HTTPResponse.json(await widgetFeed?() ?? [:])
        }
        if request.method == "GET" {
            return HTTPResponse.json(["name": "theia", "url": Self.url, "tools": toolList().map(\.name)])
        }
        guard request.method == "POST", let message = request.json else {
            return HTTPResponse(status: 400, body: "Ungültige MCP-Anfrage")
        }
        let id = message["id"]
        let method = message["method"] as? String ?? ""
        if method == "notifications/initialized" || id == nil {
            return HTTPResponse(status: 202, body: "")
        }
        do {
            let result: Any
            switch method {
            case "initialize":
                result = [
                    "protocolVersion": "2024-11-05",
                    "capabilities": ["tools": ["listChanged": false]],
                    "serverInfo": ["name": "theia", "version": "0.6.0"],
                ]
            case "tools/list":
                result = ["tools": toolList().map { ["name": $0.name, "description": $0.description, "inputSchema": $0.schema] }]
            case "tools/call":
                let params = message["params"] as? [String: Any] ?? [:]
                let name = params["name"] as? String ?? ""
                let arguments = params["arguments"] as? [String: Any] ?? [:]
                var reply = AskReply(engine: "mcp")
                let text = try await tools.run(name, arguments, into: &reply)
                tools.onAction?(reply)
                result = ["content": [["type": "text", "text": text]], "isError": false]
            case "ping":
                result = [String: String]()
            default:
                return rpcError(id, -32601, "Unbekannte Methode: \(method)")
            }
            return rpcResult(id, result)
        } catch {
            return rpcResult(id, ["content": [["type": "text", "text": error.localizedDescription]], "isError": true])
        }
    }

    private func toolList() -> [(name: String, description: String, schema: [String: Any])] {
        TheiaTools.schemas().compactMap { item in
            guard let function = item["function"] as? [String: Any],
                  let name = function["name"] as? String,
                  let description = function["description"] as? String,
                  let schema = function["parameters"] as? [String: Any] else { return nil }
            return (name, description, schema)
        }
    }

    private func rpcResult(_ id: Any?, _ result: Any) -> HTTPResponse {
        HTTPResponse.json(["jsonrpc": "2.0", "id": id ?? NSNull(), "result": result])
    }

    private func rpcError(_ id: Any?, _ code: Int, _ message: String) -> HTTPResponse {
        HTTPResponse.json(["jsonrpc": "2.0", "id": id ?? NSNull(), "error": ["code": code, "message": message]])
    }
}

private struct HTTPRequest {
    let method: String
    let path: String
    let json: [String: Any]?

    static func parse(_ data: Data) -> HTTPRequest? {
        guard let text = String(data: data, encoding: .utf8), let split = text.range(of: "\r\n\r\n") else { return nil }
        let head = String(text[..<split.lowerBound])
        let body = Data(text[split.upperBound...].utf8)
        let lines = head.split(separator: "\r\n", omittingEmptySubsequences: false)
        guard let first = lines.first else { return nil }
        let parts = first.split(separator: " ")
        guard parts.count >= 2 else { return nil }
        let length = lines.compactMap { line -> Int? in
            let pair = line.split(separator: ":", maxSplits: 1)
            guard pair.count == 2, pair[0].lowercased() == "content-length" else { return nil }
            return Int(pair[1].trimmingCharacters(in: .whitespaces))
        }.first ?? 0
        guard body.count >= length else { return nil }
        let json = (try? JSONSerialization.jsonObject(with: body.prefix(length))) as? [String: Any]
        return HTTPRequest(method: String(parts[0]), path: String(parts[1]), json: json)
    }
}

private struct HTTPResponse {
    let status: Int
    let body: String
    var contentType = "text/plain; charset=utf-8"

    var data: Data {
        let reason = [200: "OK", 202: "Accepted", 400: "Bad Request", 500: "Error"][status] ?? "OK"
        let payload = Data(body.utf8)
        let head = "HTTP/1.1 \(status) \(reason)\r\nContent-Type: \(contentType)\r\nContent-Length: \(payload.count)\r\nConnection: close\r\n\r\n"
        return Data(head.utf8) + payload
    }

    static func json(_ object: Any) -> HTTPResponse {
        let data = (try? JSONSerialization.data(withJSONObject: object)) ?? Data("{}".utf8)
        return HTTPResponse(status: 200, body: String(decoding: data, as: UTF8.self), contentType: "application/json")
    }

    init(status: Int, body: String, contentType: String = "text/plain; charset=utf-8") {
        self.status = status
        self.body = body
        self.contentType = contentType
    }
}
