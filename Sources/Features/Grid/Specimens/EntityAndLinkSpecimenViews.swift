// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// C10: Calm deterministic entity specimens (Split Email, Shipping-Label Tracking, Phone, Coordinates, Mini Calendar
/// Tear-Off Tile, and Street + Locality Address).
struct EntitySpecimenView: View {
    @Environment(\.pestoAccent) private var accent
    @Environment(\.pestoAccentLabel) private var accentLabel
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.layoutDirection) private var layoutDirection
    let specimen: EntityCardSpecimen
    let cardDimensions: CGSize
    let hasTitle: Bool

    private func scaled(_ base: CGFloat) -> CGFloat {
        CardTextScale.size(base, cardWidth: cardDimensions.width)
    }

    var body: some View {
        Group {
            switch specimen {
            case let .email(local, domain):
                emailBody(local: local, domain: domain)
            case let .tracking(carrier, grouped, lastFour):
                trackingBody(carrier: carrier, grouped: grouped, lastFour: lastFour)
            case let .phone(prefix, body):
                phoneBody(prefix: prefix, body: body)
            case let .coordinates(latitude, longitude):
                coordinatesBody(latitude: latitude, longitude: longitude)
            case let .eventDate(monthShort, dayNumber, weekdayShort, timeText, title):
                eventDateBody(
                    monthShort: monthShort,
                    dayNumber: dayNumber,
                    weekdayShort: weekdayShort,
                    timeText: timeText,
                    title: title
                )
            case let .address(street, locality):
                addressBody(street: street, locality: locality)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .padding(.top, hasTitle ? 0 : 2)
    }

    private func emailBody(local: String, domain: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            eyebrow(symbol: "envelope", label: "Email")
            Text(local)
                .scaledFont(size: scaled(19), weight: .semibold, maxScale: 1.05)
                .tracking(-0.3)
                .foregroundStyle(.primary.opacity(0.94))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .truncationMode(.tail)
            Text("@\(domain)")
                .scaledFont(size: scaled(12.5), weight: .medium, maxScale: 1.1)
                .foregroundStyle(AdaptiveContrast.quiet(contrast))
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    private func trackingBody(carrier: String, grouped: String, lastFour: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            eyebrow(symbol: "shippingbox", label: carrier)
            Text(trackingAttributed(grouped: grouped, lastFour: lastFour))
                .monospacedDigit()
                .lineLimit(cardDimensions.width < 175 ? 3 : 2)
                .minimumScaleFactor(0.85)
                .truncationMode(.head)
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    private func trackingAttributed(grouped: String, lastFour: String) -> AttributedString {
        var result = AttributedString(grouped + " ")
        result.font = .system(size: max(10, scaled(13)), weight: .regular, design: .monospaced)
        result.foregroundColor = Color.primary.opacity(contrast == .increased ? 0.90 : 0.68)
        var tail = AttributedString(lastFour)
        tail.font = .system(size: max(10, scaled(14.5)), weight: .bold, design: .monospaced)
        tail.foregroundColor = Color.primary.opacity(0.96)
        result.append(tail)
        return result
    }

    private func phoneBody(prefix: String?, body: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            eyebrow(symbol: "phone", label: "Phone")
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                if let prefix {
                    Text(prefix)
                        .scaledFont(size: scaled(14), weight: .medium, design: .monospaced, maxScale: 1.05)
                        .foregroundStyle(AdaptiveContrast.quiet(contrast))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.68)
                }
                Text(body)
                    .scaledFont(size: scaled(17), weight: .semibold, design: .monospaced, maxScale: 1.05)
                    .foregroundStyle(.primary.opacity(0.94))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.68)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    private func coordinatesBody(latitude: String, longitude: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            eyebrow(symbol: "location", label: "Coordinates")
            Text(latitude)
                .scaledFont(size: scaled(14.5), weight: .semibold, design: .monospaced, maxScale: 1.1)
                .foregroundStyle(.primary.opacity(0.94))
                .monospacedDigit()
                .lineLimit(1)
            Text(longitude)
                .scaledFont(size: scaled(14.5), weight: .semibold, design: .monospaced, maxScale: 1.1)
                .foregroundStyle(AdaptiveContrast.quiet(contrast))
                .monospacedDigit()
                .lineLimit(1)
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    private func eventDateBody(
        monthShort: String,
        dayNumber: String,
        weekdayShort: String?,
        timeText: String?,
        title: String
    )
    -> some View {
        let subtitle = [weekdayShort, timeText].compactMap(\.self).joined(separator: " \u{00B7} ")
        return HStack(alignment: .top, spacing: cardDimensions.width < 175 ? 6 : 9) {
            VStack(spacing: 0) {
                Text(monthShort)
                    .scaledFont(size: max(9, scaled(10)), weight: .bold, maxScale: 1.05)
                    .foregroundStyle(accentLabel)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 2)
                    .background(accent)
                Text(dayNumber)
                    .scaledFont(size: scaled(18), weight: .bold, design: .rounded, maxScale: 1.05)
                    .monospacedDigit()
                    .foregroundStyle(.primary.opacity(0.94))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 3)
            }
            .frame(width: scaled(42))
            .background(Color.primary.opacity(0.06))
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(
                        Color.primary.opacity(contrast == .increased ? 0.35 : 0.12),
                        lineWidth: contrast == .increased ? 1 : 0.5
                    )
            )

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .scaledFont(size: scaled(13), weight: .semibold, maxScale: 1.15)
                    .foregroundStyle(.primary.opacity(0.94))
                    .lineLimit(cardDimensions.width >= 230 ? 3 : 2)
                    .truncationMode(.tail)
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .scaledFont(size: 11, weight: .medium, maxScale: 1.15)
                        .foregroundStyle(AdaptiveContrast.quiet(contrast))
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .environment(\.layoutDirection, resolvedDirection(for: title) ?? layoutDirection)
    }

    private func addressBody(street: String, locality: String?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            eyebrow(symbol: "mappin.and.ellipse", label: "Address")
            Text(street)
                .scaledFont(size: scaled(14.5), weight: .semibold, maxScale: 1.1)
                .foregroundStyle(.primary.opacity(0.94))
                .lineLimit(2)
                .truncationMode(.tail)
            if let locality {
                Text(locality)
                    .scaledFont(size: scaled(12), weight: .regular, maxScale: 1.15)
                    .foregroundStyle(AdaptiveContrast.quiet(contrast))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .environment(\.layoutDirection, resolvedDirection(for: street) ?? layoutDirection)
    }

    private func eyebrow(symbol: String, label: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol)
                .scaledFont(size: 10, weight: .semibold, maxScale: 1.15)
                .foregroundStyle(accent)
            Text(label)
                .scaledFont(size: 10, weight: .semibold, maxScale: 1.15)
                .foregroundStyle(AdaptiveContrast.quiet(contrast))
                .lineLimit(1)
        }
    }

    private func resolvedDirection(for text: String) -> LayoutDirection? {
        switch TextDirection.forClip(type: .text, text: text) {
        case .leftToRight: .leftToRight
        case .rightToLeft: .rightToLeft
        case nil: nil
        }
    }
}

/// C5: Zero-network deterministic smart link anatomy for GitHub/GitLab, localhost, Maps, Workspace Docs, and clean
/// breadcrumb links when no OG image or rich metadata is shown.
struct SmartLinkSpecimenView: View {
    @Environment(\.pestoAccent) private var accent
    @Environment(\.colorSchemeContrast) private var contrast
    let display: LinkDisplay
    let shape: LinkShape
    let cardDimensions: CGSize
    let hasTitle: Bool

    private func scaled(_ base: CGFloat) -> CGFloat {
        CardTextScale.size(base, cardWidth: cardDimensions.width)
    }

    var body: some View {
        Group {
            switch shape {
            case let .repository(_, owner, repo, detail):
                repositoryBody(owner: owner, repo: repo, detail: detail)
            case let .localhost(host, port, path):
                localhostBody(host: host, port: port, path: path)
            case let .mapPlace(provider, place):
                mapPlaceBody(provider: provider, place: place)
            case let .meeting(provider, host, roomCode):
                meetingBody(provider: provider, host: host, roomCode: roomCode)
            case let .mediaLink(provider, host, detail, itemHint):
                mediaLinkBody(provider: provider, host: host, detail: detail, itemHint: itemHint)
            case let .slackLink(workspace, channelID, detail, messageTimestamp):
                slackLinkBody(
                    workspace: workspace, channelID: channelID, detail: detail, messageTimestamp: messageTimestamp
                )
            case let .workspaceDoc(provider, title, breadcrumb):
                workspaceDocBody(provider: provider, title: title, breadcrumb: breadcrumb)
            case let .breadcrumb(host, segments):
                breadcrumbBody(host: host, segments: segments)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .padding(.top, hasTitle ? 0 : 2)
        .environment(\.layoutDirection, .leftToRight)
    }

    private func repositoryBody(owner: String, repo: String, detail: String?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Image(systemName: shape.symbolName)
                    .scaledFont(size: 10, weight: .semibold, maxScale: 1.1)
                    .foregroundStyle(accent)
                Text("\(owner) /")
                    .scaledFont(size: 11, weight: .medium, maxScale: 1.15)
                    .foregroundStyle(AdaptiveContrast.quiet(contrast))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Text(repo)
                .scaledFont(size: scaled(16), weight: .semibold, maxScale: 1.05)
                .foregroundStyle(.primary.opacity(0.94))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .truncationMode(.tail)
            if let detail {
                HStack(spacing: 6) {
                    Text(detail)
                        .scaledFont(size: 10.5, weight: .semibold, design: .monospaced, maxScale: 1.1)
                        .foregroundStyle(accent)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(accent.opacity(0.12), in: Capsule())
                        .lineLimit(1)
                    Text(display.host)
                        .scaledFont(size: 10.5, weight: .medium, maxScale: 1.1)
                        .foregroundStyle(AdaptiveContrast.quiet(contrast))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            } else {
                Text(display.host)
                    .scaledFont(size: 10.5, weight: .medium, maxScale: 1.1)
                    .foregroundStyle(AdaptiveContrast.quiet(contrast))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
    }

    private func localhostBody(host: String, port: String?, path: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Image(systemName: "terminal")
                    .scaledFont(size: 10.5, weight: .semibold, maxScale: 1.1)
                    .foregroundStyle(accent)
                Text(host)
                    .scaledFont(size: scaled(15.5), weight: .semibold, design: .monospaced, maxScale: 1.05)
                    .foregroundStyle(.primary.opacity(0.94))
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                if let port {
                    Text(":\(port)")
                        .scaledFont(size: scaled(13.5), weight: .semibold, design: .monospaced, maxScale: 1.05)
                        .foregroundStyle(accent)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
            if let path {
                Text(path)
                    .scaledFont(size: scaled(11), weight: .regular, design: .monospaced, maxScale: 1.05)
                    .foregroundStyle(AdaptiveContrast.quiet(contrast))
                    .lineLimit(2)
                    .truncationMode(.middle)
            }
        }
    }

    private func mapPlaceBody(provider: String, place: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Image(systemName: "map")
                    .scaledFont(size: 10, weight: .semibold, maxScale: 1.1)
                    .foregroundStyle(accent)
                Text(provider)
                    .scaledFont(size: 10.5, weight: .medium, maxScale: 1.15)
                    .foregroundStyle(AdaptiveContrast.quiet(contrast))
            }
            Text(place)
                .scaledFont(size: scaled(15.5), weight: .semibold, maxScale: 1.05)
                .foregroundStyle(.primary.opacity(0.94))
                .lineLimit(2)
                .truncationMode(.tail)
        }
    }

    private func meetingBody(provider: String, host: String, roomCode: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Image(systemName: "video")
                    .scaledFont(size: 10, weight: .semibold, maxScale: 1.1)
                    .foregroundStyle(accent)
                Text(provider)
                    .scaledFont(size: 10.5, weight: .semibold, maxScale: 1.15)
                    .foregroundStyle(AdaptiveContrast.quiet(contrast))
            }
            Text(roomCode)
                .scaledFont(size: scaled(15.5), weight: .semibold, design: .monospaced, maxScale: 1.05)
                .monospacedDigit()
                .foregroundStyle(.primary.opacity(0.94))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(host)
                .scaledFont(size: 10.5, weight: .medium, maxScale: 1.1)
                .foregroundStyle(AdaptiveContrast.quiet(contrast))
                .lineLimit(1)
                .truncationMode(.tail)
        }
    }

    private func slackLinkBody(
        workspace: String, channelID: String?, detail: String?, messageTimestamp: TimeInterval?
    )
    -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Image(systemName: shape.symbolName)
                    .scaledFont(size: 10, weight: .semibold, maxScale: 1.1)
                    .foregroundStyle(accent)
                Text("Slack")
                    .scaledFont(size: 10.5, weight: .semibold, maxScale: 1.15)
                    .foregroundStyle(AdaptiveContrast.quiet(contrast))
                if let detail {
                    Text(detail)
                        .scaledFont(size: 10, weight: .semibold, maxScale: 1.1)
                        .foregroundStyle(accent)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(accent.opacity(0.12), in: Capsule())
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
            if let messageTimestamp {
                let formatted = Date(timeIntervalSince1970: messageTimestamp)
                    .formatted(.dateTime.month(.abbreviated).day().hour().minute())
                Text(formatted)
                    .scaledFont(size: scaled(15), weight: .semibold, maxScale: 1.05)
                    .monospacedDigit()
                    .foregroundStyle(.primary.opacity(0.94))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                let caption = [workspace, channelID].compactMap(\.self).joined(separator: " \u{00B7} ")
                Text(caption)
                    .scaledFont(size: 10.5, weight: .medium, design: .monospaced, maxScale: 1.1)
                    .foregroundStyle(AdaptiveContrast.quiet(contrast))
                    .lineLimit(1)
                    .truncationMode(.middle)
            } else if let channelID {
                Text(channelID)
                    .scaledFont(size: scaled(15), weight: .semibold, design: .monospaced, maxScale: 1.05)
                    .foregroundStyle(.primary.opacity(0.94))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(workspace)
                    .scaledFont(size: 10.5, weight: .medium, maxScale: 1.1)
                    .foregroundStyle(AdaptiveContrast.quiet(contrast))
                    .lineLimit(1)
                    .truncationMode(.tail)
            } else {
                Text(workspace)
                    .scaledFont(size: scaled(15.5), weight: .semibold, maxScale: 1.05)
                    .foregroundStyle(.primary.opacity(0.94))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
    }

    private func mediaLinkBody(provider: String, host: String, detail: String?, itemHint: String?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Image(systemName: shape.symbolName)
                    .scaledFont(size: 10, weight: .semibold, maxScale: 1.1)
                    .foregroundStyle(accent)
                Text(provider)
                    .scaledFont(size: 10.5, weight: .semibold, maxScale: 1.15)
                    .foregroundStyle(AdaptiveContrast.quiet(contrast))
                if let detail {
                    Text(detail)
                        .scaledFont(size: 10, weight: .semibold, maxScale: 1.1)
                        .foregroundStyle(accent)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(accent.opacity(0.12), in: Capsule())
                }
            }
            if let itemHint {
                Text(itemHint)
                    .scaledFont(
                        size: scaled(14),
                        weight: .semibold,
                        design: itemHint.hasPrefix("@") ? .default : .monospaced,
                        maxScale: 1.05
                    )
                    .foregroundStyle(.primary.opacity(0.94))
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                    .truncationMode(.tail)
                Text(host)
                    .scaledFont(size: 10.5, weight: .medium, maxScale: 1.1)
                    .foregroundStyle(AdaptiveContrast.quiet(contrast))
                    .lineLimit(1)
                    .truncationMode(.tail)
            } else {
                Text(host)
                    .scaledFont(size: scaled(15), weight: .semibold, maxScale: 1.05)
                    .foregroundStyle(.primary.opacity(0.94))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
    }

    private func workspaceDocBody(provider: String, title: String?, breadcrumb: String?) -> some View {
        let eyebrowText = [provider, breadcrumb].compactMap(\.self).joined(separator: " \u{00B7} ")
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Image(systemName: "doc.text")
                    .scaledFont(size: 10, weight: .semibold, maxScale: 1.1)
                    .foregroundStyle(accent)
                Text(eyebrowText)
                    .scaledFont(size: 10.5, weight: .medium, maxScale: 1.15)
                    .foregroundStyle(AdaptiveContrast.quiet(contrast))
                    .lineLimit(1)
            }
            Text(title ?? display.host)
                .scaledFont(size: scaled(15), weight: .semibold, maxScale: 1.05)
                .foregroundStyle(.primary.opacity(0.94))
                .lineLimit(2)
                .truncationMode(.tail)
        }
    }

    private func breadcrumbBody(host: String, segments: [String]) -> some View {
        let hostPoints = scaled(CGFloat(LinkDisplay.hostPoints(forLength: host.count)))
        return VStack(alignment: .leading, spacing: 4) {
            Text(host)
                .scaledFont(size: hostPoints, weight: .semibold, maxScale: 1.0)
                .foregroundStyle(.primary.opacity(0.92))
                .lineLimit(1)
                .minimumScaleFactor(LinkDisplay.hostMinimumScale)
                .truncationMode(.tail)
            if !segments.isEmpty {
                Text(segments.joined(separator: " \u{203A} "))
                    .scaledFont(size: scaled(11), maxScale: 1.05)
                    .foregroundStyle(AdaptiveContrast.quiet(contrast))
                    .lineLimit(2)
                    .truncationMode(.middle)
            }
        }
    }
}
