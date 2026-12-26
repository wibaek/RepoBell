import Foundation

enum GitHubNotificationsError: Error, Equatable, Sendable {
    case cliUnavailable
    case authenticationRequired
    case permissionDenied
    case rateLimited(retryAfter: TimeInterval?)
    case transportUnavailable
    case serverUnavailable(statusCode: Int)
    case requestFailed(statusCode: Int)
    case invalidResponse
}

protocol GitHubNotificationsFetching: Sendable {
    func fetchNotifications(ifModifiedSince: String?) async throws -> GitHubNotificationsFetchResult
}

struct GitHubNotificationsService: GitHubNotificationsFetching {
    private static let defaultPollInterval: TimeInterval = 60
    private static let initialEndpoint = "notifications?per_page=50"

    private let client: GitHubCLIClient
    private let now: @Sendable () -> Date

    init(
        client: GitHubCLIClient = GitHubCLIClient(),
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.client = client
        self.now = now
    }

    func fetchNotifications(ifModifiedSince: String?) async throws -> GitHubNotificationsFetchResult {
        var endpoint: String? = Self.initialEndpoint
        var visitedEndpoints = Set<String>()
        var allThreads: [GitHubNotificationThread] = []
        var firstPage = true
        var lastModified: String?
        var pollInterval = Self.defaultPollInterval

        while let currentEndpoint = endpoint {
            guard visitedEndpoints.insert(currentEndpoint).inserted else {
                throw GitHubNotificationsError.invalidResponse
            }

            let commandResult = try await runRequest(
                endpoint: currentEndpoint,
                ifModifiedSince: firstPage ? ifModifiedSince : nil
            )
            let response = try parseResponse(commandResult)

            if firstPage {
                pollInterval = Self.pollInterval(from: response)
                if response.statusCode == 304 {
                    return .notModified(pollInterval: pollInterval)
                }
                lastModified = response.header(named: "Last-Modified")
            }

            try validate(response)
            let pageThreads = try decodeThreads(from: response.body)
            allThreads.append(contentsOf: pageThreads)
            endpoint = try Self.nextEndpoint(from: response.header(named: "Link"))
            firstPage = false
        }

        return .updated(
            threads: Self.deduplicated(allThreads),
            lastModified: lastModified,
            pollInterval: pollInterval
        )
    }

    private func runRequest(
        endpoint: String,
        ifModifiedSince: String?
    ) async throws -> CommandResult {
        var arguments = [
            "api",
            "--include",
            "--method", "GET",
            endpoint,
            "-H", "Accept: application/vnd.github+json",
            "-H", "X-GitHub-Api-Version: 2022-11-28",
        ]

        if let ifModifiedSince,
           !ifModifiedSince.contains("\r"),
           !ifModifiedSince.contains("\n")
        {
            arguments.append(contentsOf: ["-H", "If-Modified-Since: \(ifModifiedSince)"])
        }

        do {
            return try await client.run(arguments: arguments)
        } catch is CancellationError {
            throw CancellationError()
        } catch GitHubCLIError.executableNotFound {
            throw GitHubNotificationsError.cliUnavailable
        } catch {
            throw GitHubNotificationsError.transportUnavailable
        }
    }

    private func parseResponse(_ commandResult: CommandResult) throws -> GitHubAPIResponse {
        do {
            return try GitHubAPIResponseParser.parse(commandResult.standardOutput)
        } catch {
            if commandResult.exitCode == 4 {
                throw GitHubNotificationsError.authenticationRequired
            }
            if commandResult.exitCode != 0 {
                throw GitHubNotificationsError.transportUnavailable
            }
            throw GitHubNotificationsError.invalidResponse
        }
    }

    private func validate(_ response: GitHubAPIResponse) throws {
        switch response.statusCode {
        case 200:
            return
        case 401:
            throw GitHubNotificationsError.authenticationRequired
        case 403:
            if response.header(named: "Retry-After") != nil
                || response.header(named: "X-RateLimit-Remaining") == "0"
            {
                throw GitHubNotificationsError.rateLimited(retryAfter: retryDelay(from: response))
            }
            throw GitHubNotificationsError.permissionDenied
        case 429:
            throw GitHubNotificationsError.rateLimited(retryAfter: retryDelay(from: response))
        case 500 ... 599:
            throw GitHubNotificationsError.serverUnavailable(statusCode: response.statusCode)
        default:
            throw GitHubNotificationsError.requestFailed(statusCode: response.statusCode)
        }
    }

    private func retryDelay(from response: GitHubAPIResponse) -> TimeInterval? {
        if let retryAfter = response.header(named: "Retry-After") {
            if let seconds = TimeInterval(retryAfter), seconds >= 0 {
                return seconds
            }

            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = TimeZone(secondsFromGMT: 0)
            formatter.dateFormat = "EEE',' dd MMM yyyy HH':'mm':'ss z"
            if let date = formatter.date(from: retryAfter) {
                return max(0, date.timeIntervalSince(now()))
            }
        }

        if let reset = response.header(named: "X-RateLimit-Reset"),
           let resetTimestamp = TimeInterval(reset)
        {
            return max(0, Date(timeIntervalSince1970: resetTimestamp).timeIntervalSince(now()))
        }

        return nil
    }

    private func decodeThreads(from data: Data) throws -> [GitHubNotificationThread] {
        do {
            let notifications = try JSONDecoder().decode([NotificationDTO].self, from: data)
            let seconds = ISO8601DateFormatter()
            let fractionalSeconds = ISO8601DateFormatter()
            fractionalSeconds.formatOptions.insert(.withFractionalSeconds)
            return try notifications.map { notification in
                guard let date = seconds.date(from: notification.updatedAt)
                    ?? fractionalSeconds.date(from: notification.updatedAt)
                else {
                    throw GitHubNotificationsError.invalidResponse
                }
                return notification.makeThread(updatedAt: date)
            }
        } catch {
            throw GitHubNotificationsError.invalidResponse
        }
    }

    private static func pollInterval(from response: GitHubAPIResponse) -> TimeInterval {
        guard let value = response.header(named: "X-Poll-Interval"),
              let interval = TimeInterval(value),
              interval > 0
        else {
            return defaultPollInterval
        }
        return interval
    }

    private static func nextEndpoint(from linkHeader: String?) throws -> String? {
        guard let linkHeader else {
            return nil
        }

        for link in linkHeader.split(separator: ",") {
            guard link.contains("rel=\"next\"") else {
                continue
            }
            guard let start = link.firstIndex(of: "<"),
                  let end = link[start...].firstIndex(of: ">")
            else {
                throw GitHubNotificationsError.invalidResponse
            }

            let urlString = String(link[link.index(after: start)..<end])
            guard let components = URLComponents(string: urlString),
                  components.scheme == "https",
                  components.host == "api.github.com",
                  components.path == "/notifications"
            else {
                throw GitHubNotificationsError.invalidResponse
            }

            var endpoint = String(components.path.dropFirst())
            if let query = components.percentEncodedQuery {
                endpoint += "?\(query)"
            }
            return endpoint
        }

        return nil
    }

    private static func deduplicated(
        _ threads: [GitHubNotificationThread]
    ) -> [GitHubNotificationThread] {
        var threadByID: [String: GitHubNotificationThread] = [:]
        var orderedIDs: [String] = []

        for thread in threads {
            if let existing = threadByID[thread.id] {
                if thread.updatedAt > existing.updatedAt {
                    threadByID[thread.id] = thread
                }
            } else {
                orderedIDs.append(thread.id)
                threadByID[thread.id] = thread
            }
        }

        return orderedIDs.compactMap { threadByID[$0] }
    }
}

private struct NotificationDTO: Decodable {
    struct Subject: Decodable {
        let title: String
        let url: URL?
        let latestCommentURL: URL?
        let type: String

        enum CodingKeys: String, CodingKey {
            case title
            case url
            case latestCommentURL = "latest_comment_url"
            case type
        }
    }

    struct Repository: Decodable {
        let fullName: String

        enum CodingKeys: String, CodingKey {
            case fullName = "full_name"
        }
    }

    let id: String
    let repository: Repository
    let subject: Subject
    let reason: String
    let unread: Bool
    let updatedAt: String

    enum CodingKeys: String, CodingKey {
        case id
        case repository
        case subject
        case reason
        case unread
        case updatedAt = "updated_at"
    }

    func makeThread(updatedAt: Date) -> GitHubNotificationThread {
        GitHubNotificationThread(
            id: id,
            repositoryFullName: repository.fullName,
            title: subject.title,
            subjectType: GitHubSubjectType(apiValue: subject.type),
            reason: reason,
            unread: unread,
            updatedAt: updatedAt,
            subjectAPIURL: subject.url,
            latestCommentAPIURL: subject.latestCommentURL,
            webURL: nil
        )
    }
}
