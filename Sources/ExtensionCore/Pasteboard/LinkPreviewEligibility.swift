// SPDX-License-Identifier: MIT
import Darwin
import Foundation

/// A link preview means Pesto requests the page, so the site sees the request. That is fine for an ordinary public
/// page and wrong for a one-time link (a password reset, an email verification, an unsubscribe), for anything that
/// carries a token, and for addresses on this Mac or its network.
public enum LinkPreviewEligibility {
    private static let secretParameterNames: Set<String> = [
        "token", "access_token", "id_token", "refresh_token", "auth", "authorization", "key", "api_key", "apikey",
        "sig", "signature", "code", "otp", "password", "passwd", "secret", "session", "sessionid", "sid", "jwt",
        "ticket", "magic", "reset", "verify", "confirm", "confirmation", "invite", "unsubscribe"
    ]

    /// A cloud store signs a download by adding parameters with these prefixes or names.
    private static let signedParameterPrefixes = ["x-amz-", "x-goog-", "x-ms-", "x-oss-"]
    private static let signedParameterNames: Set<String> = ["rlkey", "policy", "key-pair-id", "se", "sktid"]

    /// Sites where the address itself is the permission to open the page: anyone with the link can read it.
    private static let sharedDocumentHosts = [
        "docs.google.com", "drive.google.com", "notion.so", "notion.site", "slack.com", "figma.com", "1drv.ms",
        "onedrive.live.com", "wetransfer.com", "we.tl", "dropbox.com", "box.com", "airtable.com", "miro.com"
    ]

    private static let actionPathHints = [
        "reset-password", "reset_password", "/reset", "/verify", "/confirm", "/unsubscribe", "/magic", "/oauth",
        "/activate", "/invite"
    ]

    /// The address a preview would request: the link itself, or the address inside a Google or Outlook redirect
    /// wrapper. Both are judged, because the wrapper's own address says nothing about where it points.
    public static func fetchTarget(for url: URL) -> URL? {
        guard isEligible(url) else { return nil }
        let target = URLRedirectUnwrapper.unwrap(url)
        return isEligible(target) ? target : nil
    }

    public static func isEligible(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host?.lowercased(), !host.isEmpty,
              url.user == nil, url.password == nil,
              isPublicHost(host) else { return false }
        if sharedDocumentHosts.contains(where: { host == $0 || host.hasSuffix("." + $0) }) { return false }
        let path = url.path.lowercased()
        if actionPathHints.contains(where: { path.contains($0) }) { return false }
        let names = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.map { $0.name.lowercased() }
        return !(names ?? []).contains {
            secretParameterNames.contains($0) || signedParameterNames.contains($0)
                || signedParameterPrefixes.contains(where: $0.hasPrefix)
        }
    }

    /// A host is either a plain dotted-decimal address or a DNS name whose last label has a letter. Everything else is
    /// refused, because `127.1`, `0x7f.0.0.1`, `0177.0.0.1` and `2130706433` all reach loopback through the system's
    /// address parser while a string comparison calls them public.
    private static func isPublicHost(_ host: String) -> Bool {
        if host.contains(":") { return false } // an IPv6 literal
        if host == "localhost" || ["local", "internal", "localdomain", "lan", "home", "corp"].contains(where: {
            host.hasSuffix("." + $0)
        }) { return false }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2,
              labels.allSatisfy(isDNSLabel) else { return false } // a single label is an intranet host
        if labels.allSatisfy({ $0.allSatisfy(\.isASCIIDigit) }) {
            guard let octets = ipv4Octets(labels) else { return false }
            return !isPrivate(octets)
        }
        return labels.last.map { $0.contains(where: \.isASCIILetter) } ?? false
    }

    private static func isDNSLabel(_ label: Substring) -> Bool {
        !label.isEmpty && label.count <= 63 && label.allSatisfy { $0.isASCIIDigit || $0.isASCIILetter || $0 == "-" }
    }

    private static func ipv4Octets(_ labels: [Substring]) -> [Int]? {
        guard labels.count == 4 else { return nil }
        let octets = labels.compactMap { label -> Int? in
            guard label == "0" || !label.hasPrefix("0") else { return nil } // 0177 is octal to the system parser
            return Int(label).flatMap { (0...255).contains($0) ? $0 : nil }
        }
        return octets.count == 4 ? octets : nil
    }

    private static let dnsQueue = DispatchQueue(
        label: "net.copypesto.dns",
        qos: .utility,
        attributes: .concurrent
    )

    /// Resolves `host` off the Swift cooperative thread pool and rejects any private/loopback/link-local/CGNAT address.
    public static func hasOnlyPublicResolvedAddressesAsync(_ host: String) async -> Bool {
        guard !host.isEmpty else { return false }
        return await withCheckedContinuation { continuation in
            dnsQueue.async {
                continuation.resume(returning: hasOnlyPublicResolvedAddresses(host))
            }
        }
    }

    /// Resolves `host` via DNS and rejects any loopback, private, link-local, CGNAT, ULA, or unspecified address.
    /// Offline / unresolvable hosts (e.g. unit-test mocks) return `true` so `URLSession` handles them normally.
    public static func hasOnlyPublicResolvedAddresses(_ host: String) -> Bool {
        guard !host.isEmpty else { return false }
        var hints = addrinfo(
            ai_flags: 0,
            ai_family: AF_UNSPEC,
            ai_socktype: SOCK_STREAM,
            ai_protocol: 0,
            ai_addrlen: 0,
            ai_canonname: nil,
            ai_addr: nil,
            ai_next: nil
        )
        var results: UnsafeMutablePointer<addrinfo>?
        let status = getaddrinfo(host, nil, &hints, &results)
        guard status == 0, let head = results else { return true }
        defer { freeaddrinfo(head) }
        var current: UnsafeMutablePointer<addrinfo>? = head
        var buffer = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
        while let info = current {
            if let addr = info.pointee.ai_addr {
                if info.pointee.ai_family == AF_INET {
                    var sin = addr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee }
                    if inet_ntop(AF_INET, &sin.sin_addr, &buffer, socklen_t(INET_ADDRSTRLEN)) != nil {
                        if let ip = String(
                            bytes: buffer.prefix(while: { $0 != 0 }).map(UInt8.init), encoding: .utf8
                        ), isPrivateIPv4Address(ip) { return false }
                    }
                } else if info.pointee.ai_family == AF_INET6 {
                    var sin6 = addr.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { $0.pointee }
                    if inet_ntop(AF_INET6, &sin6.sin6_addr, &buffer, socklen_t(INET6_ADDRSTRLEN)) != nil {
                        if let ip = String(
                            bytes: buffer.prefix(while: { $0 != 0 }).map(UInt8.init), encoding: .utf8
                        ), isPrivateIPv6Address(ip) { return false }
                    }
                }
            }
            current = info.pointee.ai_next
        }
        return true
    }

    public static func isPrivateIPAddress(_ address: String) -> Bool {
        var cleaned = address.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("["), cleaned.hasSuffix("]") {
            cleaned = String(cleaned.dropFirst().dropLast())
        }
        if let zone = cleaned.firstIndex(of: "%") {
            cleaned = String(cleaned[..<zone])
        }
        guard !cleaned.isEmpty else { return true }
        return cleaned.contains(":") ? isPrivateIPv6Address(cleaned) : isPrivateIPv4Address(cleaned)
    }

    public static func isPrivateIPv4Address(_ address: String) -> Bool {
        var addr = in_addr()
        guard inet_pton(AF_INET, address, &addr) == 1 else { return true }
        let value = UInt32(bigEndian: addr.s_addr)
        let octets = [
            Int((value >> 24) & 0xFF),
            Int((value >> 16) & 0xFF),
            Int((value >> 8) & 0xFF),
            Int(value & 0xFF)
        ]
        return isPrivate(octets) || (octets[0] == 100 && (64...127).contains(octets[1]))
    }

    public static func isPrivateIPv6Address(_ address: String) -> Bool {
        var addr6 = in6_addr()
        guard inet_pton(AF_INET6, address, &addr6) == 1 else { return true }
        let bytes = withUnsafeBytes(of: addr6) { Array($0) }
        guard bytes.count == 16 else { return true }
        let isUnspecified = bytes.allSatisfy { $0 == 0 }
        let isLoopback = bytes.dropLast().allSatisfy { $0 == 0 } && bytes[15] == 1
        let isLinkLocal = bytes[0] == 0xFE && (bytes[1] & 0xC0) == 0x80
        let isSiteLocal = bytes[0] == 0xFE && (bytes[1] & 0xC0) == 0xC0
        let isULA = (bytes[0] & 0xFE) == 0xFC
        let isMulticast = bytes[0] == 0xFF
        let is6to4 = bytes[0] == 0x20 && bytes[1] == 0x02
        let isTeredo = bytes[0] == 0x20 && bytes[1] == 0x01 && bytes[2] == 0x00 && bytes[3] == 0x00
        let isNAT64 = bytes[0] == 0x00 && bytes[1] == 0x64 && bytes[2] == 0xFF && bytes[3] == 0x9B
            && bytes[4..<12].allSatisfy { $0 == 0 }
        let isLocalNAT64 = bytes[0] == 0x00 && bytes[1] == 0x64 && bytes[2] == 0xFF && bytes[3] == 0x9B
            && bytes[4] == 0x00 && bytes[5] == 0x01
        let isV4Translated = bytes[0..<8].allSatisfy { $0 == 0 }
            && bytes[8] == 0xFF && bytes[9] == 0xFF && bytes[10] == 0 && bytes[11] == 0
        let isV4Compatible = bytes[0..<12].allSatisfy { $0 == 0 }
        if isUnspecified || isLoopback || isLinkLocal || isSiteLocal || isULA || isMulticast || is6to4 || isTeredo
            || isLocalNAT64 || isV4Translated || isV4Compatible
        {
            return true
        }
        let isV4Mapped = bytes[0..<10].allSatisfy { $0 == 0 } && bytes[10] == 0xFF && bytes[11] == 0xFF
        if isV4Mapped || isNAT64 {
            let octets = [Int(bytes[12]), Int(bytes[13]), Int(bytes[14]), Int(bytes[15])]
            return isPrivate(octets) || (octets[0] == 100 && (64...127).contains(octets[1]))
        }
        return false
    }

    private static func isPrivate(_ octets: [Int]) -> Bool {
        let (first, second, third) = (octets[0], octets[1], octets[2])
        return first == 0 || first == 10 || first == 127 || first >= 224
            || (first == 100 && (64...127).contains(second))
            || (first == 169 && second == 254)
            || (first == 172 && (16...31).contains(second))
            || (first == 192 && second == 0 && third == 0)
            || (first == 192 && second == 168)
            || (first == 198 && (18...19).contains(second))
    }
}

private extension Character {
    var isASCIIDigit: Bool {
        isASCII && isNumber
    }

    var isASCIILetter: Bool {
        isASCII && isLetter
    }
}
