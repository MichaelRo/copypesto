// SPDX-License-Identifier: MIT
import Foundation
import PestoCore
import Testing

@Suite("LinkShape Tier 1 & Tier 2 providers and anti-spoofing guardrails")
struct LinkShapeProvidersTests {
    @Test("Tier 1 links: Reddit, App Store, Slack, and Google Maps dir/coords parse cleanly")
    func whenParsingTier1NavigationAndChatLinks_thenAnatomyShowsAndTokensScrub() {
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
                == .slackLink(
                    workspace: "acme", channelID: "C04N82K1L", detail: "Message", messageTimestamp: 1_735_300_000
                )
        )
        #expect(
            LinkShape.parse(host: "acme.slack.com", path: "/archives/D04N82K1L")
                == .slackLink(workspace: "acme", channelID: "D04N82K1L", detail: "DM", messageTimestamp: nil)
        )
        #expect(
            LinkShape.parse(host: "www.google.com", path: "/maps/dir/San+Francisco/SFO+Airport/@37.6213,-122.379,11z")
                == .mapPlace(provider: "Google Maps", place: "Directions \u{2192} SFO Airport")
        )
        #expect(
            LinkShape.parse(host: "www.google.com", path: "/maps/dir/SF/SFO/am=t")
                == .mapPlace(provider: "Google Maps", place: "Directions \u{2192} SFO")
        )
        #expect(
            LinkShape.parse(host: "maps.google.com", path: "/@37.7749,-122.4194,15z")
                == .mapPlace(provider: "Google Maps", place: "37.7749\u{00B0} N, 122.4194\u{00B0} W")
        )
    }

    @Test("Tier 1 links: Wikipedia UTF-8, Amazon, Stack Overflow, and Discord parse cleanly")
    func whenParsingTier1ReferenceAndCommerceLinks_thenCleanTitlesShow() {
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
        #expect(
            LinkShape.parse(host: "discord.com", path: "/channels/111/222/333")
                == .mediaLink(provider: "Discord", host: "discord.com", detail: "Message", itemHint: nil)
        )
    }

    @Test("Tier 2 links: AI chats, Drive, Dropbox, and Messenger scrub UUIDs and private invites")
    func whenParsingTier2AIChatCloudAndMessengerLinks_thenTokensScrub() {
        #expect(
            LinkShape.parse(host: "claude.ai", path: "/share/550e8400-e29b-41d4-a716-446655440000")
                == .workspaceDoc(provider: "Claude", title: nil, breadcrumb: "Shared Chat")
        )
        #expect(
            LinkShape.parse(host: "chatgpt.com", path: "/c/550e8400-e29b-41d4-a716-446655440000")
                == .workspaceDoc(provider: "ChatGPT", title: nil, breadcrumb: "Chat")
        )
        #expect(
            LinkShape.parse(host: "www.perplexity.ai", path: "/search/swift-actor-isolation-AbCd1234EfGh5678")
                == .workspaceDoc(provider: "Perplexity", title: "swift actor isolation", breadcrumb: "Search")
        )
        #expect(
            LinkShape.parse(host: "www.perplexity.ai", path: "/search/what-is-internationalization")
                == .workspaceDoc(provider: "Perplexity", title: "what is internationalization", breadcrumb: "Search")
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
            LinkShape.parse(host: "www.dropbox.com", path: "/scl/fi/short.tok")
                == .workspaceDoc(provider: "Dropbox", title: nil, breadcrumb: "File")
        )
        #expect(
            LinkShape.parse(host: "m.me", path: "/pestoapp")
                == .mediaLink(provider: "Messenger", host: "m.me", detail: "Chat", itemHint: "@pestoapp")
        )
        #expect(
            LinkShape.parse(host: "m.me", path: "/j/AbCdPrivateGroupInvite")
                == .mediaLink(provider: "Messenger", host: "m.me", detail: "Group", itemHint: nil)
        )
    }

    @Test("Tier 2 links: registries, Podcasts, Threads/Bluesky, Substack, Medium, and Obsidian Publish")
    func whenParsingTier2DeveloperAndPublishingLinks_thenCleanAnatomyShows() {
        #expect(
            LinkShape.parse(host: "www.npmjs.com", path: "/package/@scope/pesto-cli")
                == .workspaceDoc(provider: "npm", title: "@scope/pesto-cli", breadcrumb: "Package")
        )
        #expect(
            LinkShape.parse(host: "pypi.org", path: "/project/httpx")
                == .workspaceDoc(provider: "PyPI", title: "httpx", breadcrumb: "Package")
        )
        #expect(
            LinkShape.parse(host: "crates.io", path: "/crates/serde")
                == .workspaceDoc(provider: "crates.io", title: "serde", breadcrumb: "Crate")
        )
        #expect(
            LinkShape.parse(host: "swiftpackageindex.com", path: "/apple/swift-crypto")
                == .repository(host: "swiftpackageindex.com", owner: "apple", repo: "swift-crypto", detail: nil)
        )
        #expect(
            LinkShape.parse(host: "podcasts.apple.com", path: "/us/podcast/atp-accidental-tech/id617416468")
                == .mediaLink(
                    provider: "Apple Podcasts", host: "podcasts.apple.com", detail: "Podcast",
                    itemHint: "atp accidental tech"
                )
        )
        #expect(
            LinkShape.parse(host: "www.threads.net", path: "/@copypesto/post/C12345")
                == .mediaLink(provider: "Threads", host: "threads.net", detail: "Post", itemHint: "@copypesto")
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
            LinkShape.parse(host: "medium.com", path: "/p/a1b2c3d4e5f6")
                == .workspaceDoc(provider: "Medium", title: nil, breadcrumb: "Article")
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
            ("en.wikipedia.org", "/wiki/Special%3APreferences"),
            ("en.wikipedia.org", "/wiki/User_talk%3AFoo"),
            ("medium.com", "/@author/followers"),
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

    @Test("GHE and self-hosted GitLab PR, MR, issue, commit, and release links preserve repository anatomy and host")
    func whenParsingGHEAndSelfHostedForgeLinks_thenRepositoryAnatomyAndPRNumbersShow() {
        #expect(
            LinkShape.parse(host: "github.corp.example.com", path: "/team/service/pull/42")
                == .repository(host: "github.corp.example.com", owner: "team", repo: "service", detail: "PR #42")
        )
        #expect(
            LinkShape.parse(host: "code.example.org", path: "/org/repo/pull/991/files?w=1")
                == .repository(host: "code.example.org", owner: "org", repo: "repo", detail: "PR #991")
        )
        #expect(
            LinkShape.parse(host: "acme.ghe.com", path: "/platform/api/issues/7")
                == .repository(host: "acme.ghe.com", owner: "platform", repo: "api", detail: "Issue #7")
        )
        #expect(
            LinkShape.parse(host: "acme.ghe.com", path: "/platform/api/issues/7").searchableProvider == "GitHub"
        )
        let gitlabMR = LinkShape.parse(host: "git.example.com", path: "/group/sub/repo/-/merge_requests/12")
        #expect(
            gitlabMR == .repository(host: "git.example.com", owner: "group/sub", repo: "repo", detail: "MR !12")
        )
        #expect(gitlabMR.searchableProvider == nil)
        #expect(
            LinkShape.parse(host: "code.example.org", path: "/org/repo/commit/a1b2c3d4e5f6")
                == .repository(host: "code.example.org", owner: "org", repo: "repo", detail: "Commit a1b2c3d")
        )
        #expect(
            LinkShape.parse(host: "code.example.org", path: "/org/repo/releases/tag/v2.4.0")
                == .repository(host: "code.example.org", owner: "org", repo: "repo", detail: "Release v2.4.0")
        )
        #expect(
            LinkShape.parse(host: "user:pass@github.corp.example.com", path: "/org/repo/pull/5?token=secret")
                == .repository(host: "github.corp.example.com", owner: "org", repo: "repo", detail: "PR #5")
        )
        #expect(
            LinkShape.parse(host: "github.corp.example.com", path: "/team/svc/PULL/42")
                == .repository(host: "github.corp.example.com", owner: "team", repo: "svc", detail: "PR #42")
        )
        #expect(
            LinkShape.parse(host: "github.com", path: "/org/repo/releases/tag/ios/v2.4.0")
                == .repository(host: "github.com", owner: "org", repo: "repo", detail: "Release ios/v2.4.0")
        )
    }

    @Test("GHE parsing never hijacks known providers or spoofed phishing subdomains")
    func whenSpoofedOrKnownProviderUsesForgeLabel_thenNeverMisclassifiedAsRepository() {
        #expect(
            LinkShape.parse(host: "github.zoom.us", path: "/j/1234567890")
                == .meeting(provider: "Zoom", host: "github.zoom.us", roomCode: "123 456 7890")
        )
        #expect(
            LinkShape.parse(host: "github.slack.com", path: "/archives/C04N82K1L/p1735300000123456")
                == .slackLink(
                    workspace: "github", channelID: "C04N82K1L", detail: "Message", messageTimestamp: 1_735_300_000
                )
        )
        #expect(
            LinkShape.parse(host: "gitlab.atlassian.net", path: "/browse/ENG-42")
                == .workspaceDoc(provider: "Jira", title: "ENG-42", breadcrumb: "gitlab.atlassian.net")
        )
        for (host, path) in [
            ("blog.example.com", "/2026/12/pull/something"),
            ("github.com.evil.com", "/apple/swift/pull/1"),
            ("api.github.com.evil.com", "/apple/swift/pull/1"),
            ("login.gitlab.com.evil.com", "/org/repo/-/merge_requests/1"),
            ("org.ghe.com.evil.com", "/apple/swift/pull/1"),
            ("github.evil.com", "/apple/swift"),
            ("news.example.com", "/press/2026/releases/tag/earnings"),
            ("github.blog", "/changelog/2026-12-01")
        ] {
            if case .breadcrumb = LinkShape.parse(host: host, path: path) {
                // Expected
            } else {
                Issue.record("Expected plain .breadcrumb for \(host)\(path)")
            }
        }
    }
}
