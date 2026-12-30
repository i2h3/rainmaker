// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

public extension Server {
    ///
    /// List the providers of the server's unified search, each of which covers one part of it, such as files, Talk messages, notes or calendar events.
    ///
    /// Which ones there are depends on the installed apps, on what the administrator allows and on the account. ``search(_:in:limit:)`` searches one of them.
    ///
    /// > Important: A provider can pass the term on to a service outside of the server, which ``SearchProvider/isExternal`` tells. Do not search those unless the user wants that.
    ///
    /// - Returns: The providers in the order the server presents them in.
    ///
    /// - Throws:
    ///     - ``RainmakerError/credentialsRequired`` when no credentials are set.
    ///     - ``RainmakerError/unexpectedStatus(code:)`` for any non-success response, such as `401` when the server rejects the credentials.
    ///     - ``RainmakerError/responseDecodingFailed(reason:)`` when the server answers with something other than a list of providers.
    ///     - Any other error that might occur during retrieval.
    ///
    func searchProviders() async throws -> [SearchProvider] {
        logger.debug("Fetching the search providers...")
        let envelope = try await searchResponse(SearchProvidersResponse.self, for: "search/providers", describing: "a list of search providers")

        return envelope.ocs.data.map { SearchProvider(id: $0.id, app: $0.appId, name: $0.name, icon: resolvedAddress($0.icon), isExternal: $0.isExternalProvider ?? false) }
    }

    ///
    /// Search one part of the server by a term, as the unified search in the web interface does.
    ///
    /// The server has no request which searches everything. To do so, call this for every provider ``searchProviders()`` lists, at the same time if the results have to be there soon.
    ///
    /// What matches a term and how the results are sorted is up to the provider.
    /// The server caps `limit` at 25 unless its administrator configured another number, and some providers ignore it and return everything they find.
    /// These are the first results only, so a more exact term is the way to those after them.
    ///
    /// This is a single request without any state, and cancelling the calling task cancels it, for example because the user went on typing.
    ///
    /// - Parameters:
    ///     - term: What to search for.
    ///     - provider: The ``SearchProvider/id`` of the provider to search.
    ///     - limit: How many results to ask for, which has to be at least `1`. Defaults to `25`.
    ///
    /// - Returns: The results in the order of the provider, which are empty when it found nothing.
    ///
    /// - Throws:
    ///     - ``RainmakerError/credentialsRequired`` when no credentials are set.
    ///     - ``RainmakerError/unexpectedStatus(code:)`` with `400` when the term is empty, consists of white space only or is shorter than the administrator of the server demands.
    ///     - ``RainmakerError/unexpectedStatus(code:)`` with `500` when the server has no such provider or the provider fails.
    ///     - ``RainmakerError/unexpectedStatus(code:)`` for any other non-success response, such as `401` when the server rejects the credentials.
    ///     - ``RainmakerError/responseDecodingFailed(reason:)`` when the server answers with something other than search results.
    ///     - Any other error that might occur during the search.
    ///
    func search(_ term: String, in provider: String, limit: Int = 25) async throws -> [SearchResult] {
        logger.debug("Searching \(provider) for \"\(term)\"...")
        let queryItems = [URLQueryItem(name: "term", value: term), URLQueryItem(name: "limit", value: "\(limit)")]
        let envelope = try await searchResponse(SearchResponse.self, for: "search/providers/\(provider)/search", queryItems: queryItems, describing: "search results")

        return envelope.ocs.data.entries.map { SearchResult(title: $0.title, subtitle: $0.subline, address: resolvedAddress($0.resourceUrl), thumbnail: resolvedAddress($0.thumbnailUrl), attributes: $0.attributes) }
    }

    // MARK: - Private

    ///
    /// Send a request of the unified search and decode its answer, which ``searchProviders()`` and ``search(_:in:limit:)`` share.
    ///
    private func searchResponse<Payload: Decodable>(_: Payload.Type, for path: String, queryItems: [URLQueryItem] = [], describing expectation: String) async throws -> Payload {
        try requireCredentials()

        let request = try makeOCSRequest(for: path, method: .get, queryItems: queryItems)
        let (data, urlResponse) = try await session.data(for: request)

        guard let response = urlResponse as? HTTPURLResponse else {
            throw RainmakerError.responseDecodingFailed(reason: "Failed to cast URLResponse to HTTPURLResponse.")
        }

        // The search is part of every installation, so a missing route is not a condition of its own.
        guard response.status == .ok else {
            throw RainmakerError.unexpectedStatus(code: response.statusCode)
        }

        return try decodePayload(Payload.self, from: data, describing: expectation)
    }

    ///
    /// The complete address for what a provider sends, which is either complete already or a path from the root of the host, or `nil` for an empty string.
    ///
    private func resolvedAddress(_ string: String) -> URL? {
        guard string.isEmpty == false else {
            return nil
        }

        // Some providers put names into an address as they are, and before iOS 17 and macOS 14 `URL` refuses what has to be encoded, such as a space.
        let encoded = string.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed.union(CharacterSet(charactersIn: "#%"))) ?? string

        return (URL(string: string, relativeTo: address) ?? URL(string: encoded, relativeTo: address))?.absoluteURL
    }
}
