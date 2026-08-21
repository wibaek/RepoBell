import Foundation

struct GitHubAPIResponse: Equatable, Sendable {
    let statusCode: Int
    let headers: [String: String]
    let body: Data

    func header(named name: String) -> String? {
        headers[name.lowercased()]
    }
}

enum GitHubAPIResponseParserError: Error, Equatable, Sendable {
    case invalidEncoding
    case missingHeaderTerminator
    case invalidStatusLine
    case invalidHeader
}

enum GitHubAPIResponseParser {
    static func parse(_ data: Data) throws -> GitHubAPIResponse {
        guard let output = String(data: data, encoding: .utf8) else {
            throw GitHubAPIResponseParserError.invalidEncoding
        }

        let normalizedOutput = output.replacingOccurrences(of: "\r\n", with: "\n")
        guard let separatorRange = normalizedOutput.range(of: "\n\n") else {
            throw GitHubAPIResponseParserError.missingHeaderTerminator
        }

        let headerSection = normalizedOutput[..<separatorRange.lowerBound]
        let body = normalizedOutput[separatorRange.upperBound...]
        var lines = headerSection.split(separator: "\n", omittingEmptySubsequences: false)
        guard let statusLine = lines.first else {
            throw GitHubAPIResponseParserError.invalidStatusLine
        }
        lines.removeFirst()

        let statusComponents = statusLine.split(separator: " ", maxSplits: 2)
        guard statusComponents.count >= 2,
              statusComponents[0].hasPrefix("HTTP/"),
              let statusCode = Int(statusComponents[1])
        else {
            throw GitHubAPIResponseParserError.invalidStatusLine
        }

        var headers: [String: String] = [:]
        for line in lines {
            guard let separator = line.firstIndex(of: ":") else {
                throw GitHubAPIResponseParserError.invalidHeader
            }

            let name = line[..<separator]
                .trimmingCharacters(in: .whitespaces)
                .lowercased()
            let value = line[line.index(after: separator)...]
                .trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else {
                throw GitHubAPIResponseParserError.invalidHeader
            }
            headers[name] = value
        }

        return GitHubAPIResponse(
            statusCode: statusCode,
            headers: headers,
            body: Data(body.utf8)
        )
    }
}
