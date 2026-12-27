// SPDX-License-Identifier: MIT
import Foundation
import PestoCore
import Testing

@Suite("LinkShape Tier 1 & Tier 2 providers and anti-spoofing guardrails")
struct LinkShapeProvidersTests {
    @Test("Tier 1 links (Reddit, App Store, Slack, Maps dir/coords, Wikipedia, Amazon, SO, Discord) parse cleanly")
    func whenParsingTier1Links_thenHumanAnatomyShowsAndOpaqueTokensScrub() {
        #expect(
            LinkShape.parse(host: "www.reddit.com", path: "/r/MacApps/comments/1k8x9z/built_a_native_clipboard/")
                == .mediaLink(
                    provider: "Reddit", host: "reddit.com", detail: "r/MacApps", itemHint: "built a native clipboard"
                )
        )
        #expect(
            LinkShape.parse(host: "www.reddit.com", path: "/r/MacApps/s/AbCd123456")
                == .mediaLink(provider: "Reddit", host: "reddit.com", detail: "r/MacApps", itemHint: nil)
        )
        #expect(
            LinkShape.parse(host: "apps.apple.com", path: "/us/app/pesto-clipboard-manager/id6836985597")
                == .mediaLink(
                    provider: "App Store", host: "apps.apple.com", detail: "App", itemHint: "pesto clipboard manager"
                )
        )
        #expect(
            LinkShape.parse(host: "acme.slack.com", path: "/archives/C04N82K1L/p1735300000123456")
                == .mediaLink(provider: "Slack", host: "acme.slack.com", detail: "Message", itemHint: nil)
        )
        #expect(
            LinkShape.parse(host: "www.google.com", path: "/maps/dir/San+Francisco/SFO+Airport/@37.6213,-122.379,11z")
                == .mapPlace(provider: "Google Maps", place: "Directions \u{2192} SFO Airport")
        )
        #expect(
            LinkShape.parse(host: "www.google.com", path: "/maps/@37.7749,-122.4194,15z")
                == .mapPlace(provider: "Google Maps", place: "37.7749\u{00B0} N, 122.4194\u{00B0} W")
        )
        #expect(
            LinkShape.parse(host: "he.wikipedia.org", path: "/wiki/%D7%A4%D7%A1%D7%98%D7%95")
                == .workspaceDoc(
                    provider: "Wikipedia",
                    title: "\u{05E4}\u{05E1}\u{05D8}\u{05D5}",
                    breadcrumb: "he.wikipedia.org"
                )
        )
        #expect(
            LinkShape.parse(host: "www.amazon.com", path: "/Bialetti-Moka-Express/dp/B00004RFRU?tag=aff-20")
                == .mediaLink(
                    provider: "Amazon", host: "amazon.com", detail: "Product", itemHint: "Bialetti Moka Express"
                )
        )
        #expect(
            LinkShape.parse(host: "stackoverflow.com", path: "/questions/123456/swiftui-layout-bug")
                == .workspaceDoc(
                    provider: "Stack Overflow", title: "swiftui layout bug", breadcrumb: "stackoverflow.com"
                )
        )
        #expect(
            LinkShape.parse(host: "discord.gg", path: "/SecretInviteCode")
                == .mediaLink(provider: "Discord", host: "discord.gg", detail: "Invite", itemHint: nil)
        )
    }

    @Test("Tier 2 links parse cleanly and scrub UUIDs, private group invites, and DIDs")
    func whenParsingTier2Links_thenCleanTitlesShowAndSecretsOrUUIDsScrub() {
        #expect(
            LinkShape.parse(host: "claude.ai", path: "/share/550e8400-e29b-41d4-a716-446655440000")
                == .workspaceDoc(provider: "Claude", title: nil, breadcrumb: "Shared Chat")
        )
        #expect(
            LinkShape.parse(host: "chatgpt.com", path: "/c/550e8400-e29b-41d4-a716-446655440000")
                == .workspaceDoc(provider: "ChatGPT", title: nil, breadcrumb: "Chat")
        )
        #expect(
            LinkShape.parse(host: "drive.google.com", path: "/drive/u/0/folders/1a2B3c4D5e6F7g8H9i0J")
                == .workspaceDoc(provider: "Google Drive", title: nil, breadcrumb: "Folder")
        )
        #expect(
            LinkShape.parse(host: "www.dropbox.com", path: "/scl/fi/opaquehash123456789/Quarterly_Plan.pdf")
                == .workspaceDoc(provider: "Dropbox", title: "Quarterly_Plan.pdf", breadcrumb: "File")
        )
        #expect(
            LinkShape.parse(host: "m.me", path: "/pestoapp")
                == .mediaLink(provider: "Messenger", host: "m.me", detail: "Chat", itemHint: "@pestoapp")
        )
        #expect(
            LinkShape.parse(host: "m.me", path: "/j/AbCdPrivateGroupInvite")
                == .mediaLink(provider: "Messenger", host: "m.me", detail: "Group", itemHint: nil)
        )
        #expect(
            LinkShape.parse(host: "www.npmjs.com", path: "/package/@scope/pesto-cli")
                == .workspaceDoc(provider: "npm", title: "@scope/pesto-cli", breadcrumb: "Package")
        )
        #expect(
            LinkShape.parse(host: "podcasts.apple.com", path: "/us/podcast/atp-accidental-tech/id617416468")
                == .mediaLink(
                    provider: "Apple Podcasts", host: "podcasts.apple.com", detail: "Podcast",
                    itemHint: "atp accidental tech"
                )
        )
        #expect(
            LinkShape.parse(host: "bsky.app", path: "/profile/copypesto.net/post/3abc123")
                == .mediaLink(provider: "Bluesky", host: "bsky.app", detail: "Post", itemHint: "@copypesto.net")
        )
        #expect(
            LinkShape.parse(host: "bsky.app", path: "/profile/did:plc:abc12345/post/3abc123")
                == .mediaLink(provider: "Bluesky", host: "bsky.app", detail: "Post", itemHint: nil)
        )
        #expect(
            LinkShape.parse(host: "stratechery.substack.com", path: "/p/local-first-mac-apps")
                == .workspaceDoc(provider: "Substack", title: "local first mac apps", breadcrumb: "stratechery")
        )
        #expect(
            LinkShape.parse(host: "medium.com", path: "/@author/designing-calm-cards-a1b2c3d4e5f6")
                == .workspaceDoc(provider: "Medium", title: "designing calm cards", breadcrumb: "@author")
        )
        #expect(
            LinkShape.parse(host: "publish.obsidian.md", path: "/myvault/Projects/Roadmap")
                == .workspaceDoc(provider: "Obsidian", title: "Roadmap", breadcrumb: "myvault")
        )
    }

    @Test("Anti-spoofing: spoofed hosts, shorteners, and private/special namespaces stay plain breadcrumbs")
    func whenSpoofedOrShortenerHost_thenFallsBackToBreadcrumb() {
        let cases: [(String, String)] = [
            ("amazon.evil.com", "/Product/dp/B00004RFRU"),
            ("a.co", "/d/AbCdEfG"),
            ("amzn.to", "/3xYz123"),
            ("maps.app.goo.gl", "/abc123"),
            ("cdn.discordapp.com", "/attachments/123/456/img.png"),
            ("en.wikipedia.org", "/wiki/Special:Preferences"),
            ("evil.wikipedia.org", "/wiki/Spoofed"),
            ("api.slack.com", "/methods/chat.postMessage"),
            ("www.yahoo.com", "/news/some-story.html")
        ]
        for (host, path) in cases {
            if case .breadcrumb = LinkShape.parse(host: host, path: path) {
                // Expected
            } else {
                Issue.record("Expected plain .breadcrumb for \(host)\(path)")
            }
        }
    }

    @Test("HistoryIndex indexes new Tier 1 & Tier 2 provider names cleanly")
    func whenSearchingNewProviders_thenMatchingClipsReturn() {
        let reddit = ClipboardItem(
            type: .url, sourceAppName: "Safari", previewText: "https://www.reddit.com/r/MacApps",
            contentHash: "r1", byteSize: 32, deviceID: "d", sequenceNumber: 1
        )
        let claude = ClipboardItem(
            type: .url, sourceAppName: "Safari",
            previewText: "https://claude.ai/chat/550e8400-e29b-41d4-a716-446655440000",
            contentHash: "r2", byteSize: 58, deviceID: "d", sequenceNumber: 2
        )
        let obsidian = ClipboardItem(
            type: .url, sourceAppName: "Safari", previewText: "https://publish.obsidian.md/myvault/Roadmap",
            contentHash: "r3", byteSize: 43, deviceID: "d", sequenceNumber: 3
        )
        let index = HistoryIndex(items: [reddit, claude, obsidian])
        #expect(index.matching(HistoryCriteria(query: "reddit")) == [reddit.id])
        #expect(index.matching(HistoryCriteria(query: "claude")) == [claude.id])
        #expect(index.matching(HistoryCriteria(query: "obsidian")) == [obsidian.id])
    }
}
