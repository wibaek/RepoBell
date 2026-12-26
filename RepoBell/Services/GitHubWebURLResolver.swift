import Foundation

enum GitHubWebURLResolutionError: Error, Equatable, Sendable {
    case cliUnavailable
    case authenticationRequired
    case permissionDenied
    case transportUnavailable
    case resourceUnavailable
    case serverUnavailable(statusCode: Int)
    case requestFailed(statusCode: Int)
    case invalidResponse
}

protocol GitHubWebURLResolving: Sendable {
    func resolveWebURL(for thread: GitHubNotificationThread) async throws -> URL
}

actor GitHubWebURLResolver: GitHubWebURLResolving {
    private let client: GitHubCLIClient
    private static let cacheLimit = 2 * RepoBellPreferences.maximumRecentNotificationLimit
    private var cachedWebURLByAPIURL: [URL: URL] = [:]
    private var cacheKeys: [URL] = []
    private var oldestKeyIndex = 0

    init(client: GitHubCLIClient = GitHubCLIClient()) {
        self.client = client
    }

    func resolveWebURL(for thread: GitHubNotificationThread) async throws -> URL {
        if let webURL = thread.webURL,
           GitHubURLPolicy.isSafeWebURL(webURL)
        {
            return webURL
        }

        let candidates = Self.uniqueCandidates([
            thread.latestCommentAPIURL,
            thread.subjectAPIURL,
        ])
        guard !candidates.isEmpty else {
            throw GitHubWebURLResolutionError.resourceUnavailable
        }

        for apiURL in candidates {
            guard let endpoint = Self.safeEndpoint(from: apiURL) else {
                continue
            }
            if let cachedURL = cachedWebURLByAPIURL[apiURL] {
                return cachedURL
            }

            do {
                let webURL = try await resolve(endpoint: endpoint)
                cache(webURL, for: apiURL)
                return webURL
            } catch GitHubWebURLResolutionError.resourceUnavailable {
                continue
            }
        }

        throw GitHubWebURLResolutionError.resourceUnavailable
    }

    private func cache(_ webURL: URL, for apiURL: URL) {
        // Another lookup for the same key may have finished while awaiting gh.
        guard cachedWebURLByAPIURL.updateValue(webURL, forKey: apiURL) == nil else {
            return
        }
        if cacheKeys.count < Self.cacheLimit {
            cacheKeys.append(apiURL)
        } else {
            cachedWebURLByAPIURL.removeValue(forKey: cacheKeys[oldestKeyIndex])
            cacheKeys[oldestKeyIndex] = apiURL
            oldestKeyIndex = (oldestKeyIndex + 1) % Self.cacheLimit
        }
    }

    private func resolve(endpoint: String) async throws -> URL {
        let result: CommandResult
        do {
            result = try await client.run(arguments: [
                "api",
                "--include",
                "--method", "GET",
                endpoint,
                "-H", "Accept: application/vnd.github+json",
                "-H", "X-GitHub-Api-Version: 2022-11-28",
                "--jq", ".html_url",
            ])
        } catch is CancellationError {
            throw CancellationError()
        } catch GitHubCLIError.executableNotFound {
            throw GitHubWebURLResolutionError.cliUnavailable
        } catch {
            throw GitHubWebURLResolutionError.transportUnavailable
        }

        let response: GitHubAPIResponse
        do {
            response = try GitHubAPIResponseParser.parse(result.standardOutput)
        } catch {
            if result.exitCode == 4 {
                throw GitHubWebURLResolutionError.authenticationRequired
            }
            if result.exitCode != 0 {
                throw GitHubWebURLResolutionError.transportUnavailable
            }
            throw GitHubWebURLResolutionError.invalidResponse
        }

        switch response.statusCode {
        case 200:
            break
        case 401:
            throw GitHubWebURLResolutionError.authenticationRequired
        case 403:
            throw GitHubWebURLResolutionError.permissionDenied
        case 404:
            throw GitHubWebURLResolutionError.resourceUnavailable
        case 500 ... 599:
            throw GitHubWebURLResolutionError.serverUnavailable(statusCode: response.statusCode)
        default:
            throw GitHubWebURLResolutionError.requestFailed(statusCode: response.statusCode)
        }

        guard let output = String(data: response.body, encoding: .utf8) else {
            throw GitHubWebURLResolutionError.invalidResponse
        }
        let value = output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let webURL = URL(string: value),
              GitHubURLPolicy.isSafeWebURL(webURL)
        else {
            throw GitHubWebURLResolutionError.invalidResponse
        }

        return webURL
    }

    private static func safeEndpoint(from apiURL: URL) -> String? {
        guard let components = URLComponents(url: apiURL, resolvingAgainstBaseURL: false),
              components.scheme?.lowercased() == "https",
              components.host?.lowercased() == "api.github.com",
              components.user == nil,
              components.password == nil,
              components.port == nil,
              components.fragment == nil,
              components.path.hasPrefix("/"),
              components.path.count > 1
        else {
            return nil
        }

        var endpoint = String(components.percentEncodedPath.dropFirst())
        if let query = components.percentEncodedQuery {
            endpoint += "?\(query)"
        }
        return endpoint
    }

    private static func uniqueCandidates(_ values: [URL?]) -> [URL] {
        var visited = Set<URL>()
        return values.compactMap { $0 }.filter { visited.insert($0).inserted }
    }
}
