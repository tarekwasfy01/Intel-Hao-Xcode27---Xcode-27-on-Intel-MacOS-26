import Foundation

@main
struct InstallerVersionOrderingTest {
    static func main() {
        let ordered = [
            "v0.2.0-beta2", "v0.2.0-beta3", "v0.2.0-beta3.5",
            "v0.2.0-beta3.10", "v0.2.0-beta4", "v0.2.0-rc1", "v0.2.0"
        ]
        for pair in zip(ordered, ordered.dropFirst()) {
            precondition(InstallerVersionOrdering.isNewer(pair.1, than: pair.0), "expected \(pair.1) > \(pair.0)")
            precondition(!InstallerVersionOrdering.isNewer(pair.0, than: pair.1), "expected no downgrade from \(pair.1) to \(pair.0)")
        }
        precondition(InstallerVersionOrdering.isNewer("0.2.0-beta3-preview5", than: "0.2.0-beta3-preview4"))
        precondition(InstallerVersionOrdering.isNewer("0.2.0-beta3", than: "0.2.0-beta3-preview99"))
        precondition(!InstallerVersionOrdering.isNewer("0.2.0-beta3", than: "0.2.0-beta3"))
        precondition(InstallerVersionOrdering.isNewer("0.2.1", than: "0.2.0"))
        precondition(InstallerVersionOrdering.isNewer("0.10.0", than: "0.9.9"))
        precondition(InstallerVersionOrdering.isNewer("0.2.0-beta10", than: "0.2.0-beta9"))
        precondition(InstallerVersionOrdering.isNewer("0.2.0-alpha17", than: "0.2.0-alpha9"))
        precondition(InstallerVersionOrdering.runtimeVersion(from: "hao-v0.2.0-beta3-runtime") == "v0.2.0-beta3")
        precondition(InstallerVersionOrdering.runtimeVersion(from: "hao-v0.2.0-beta3.5-runtime") == "v0.2.0-beta3.5")
        precondition(InstallerVersionOrdering.runtimeVersion(from: "hao-v0.2.0-beta3") == nil)
        precondition(GitHubReleasePagination.nextURL(in: #"<https://api.github.test/releases?page=2>; rel="next", <https://api.github.test/releases?page=4>; rel="last""#)?.absoluteString == "https://api.github.test/releases?page=2")
        precondition(GitHubReleasePagination.nextURL(in: #"<https://api.github.test/releases?page=1>; rel="prev""#) == nil)
        precondition(!InstallerVersionOrdering.isNewer("0.2.0-beta2", than: "0.2.0-beta3.5"))
        for invalid in ["", "latest", "0.2", "0.2.0-beta3junk", "0.2.0-rc", "0.2.0-beta999999999999999999999"] {
            precondition(!InstallerVersionOrdering.isNewer(invalid, than: "0.2.0-beta2"), "accepted invalid tag \(invalid)")
            precondition(!InstallerVersionOrdering.isNewer("0.2.0-beta4", than: invalid), "replaced unparseable current tag \(invalid)")
        }
        let versions = ["0.1.0", "0.2.0-alpha1", "0.2.0-beta3", "0.2.0-beta3.5", "0.2.0-rc1", "0.2.0", "0.10.0"]
        for a in versions {
            precondition(!InstallerVersionOrdering.isNewer(a, than: a), "ordering is not irreflexive for \(a)")
            for b in versions where a != b {
                if InstallerVersionOrdering.isNewer(a, than: b) {
                    precondition(!InstallerVersionOrdering.isNewer(b, than: a), "ordering is not antisymmetric: \(a), \(b)")
                    for c in versions where InstallerVersionOrdering.isNewer(b, than: c) {
                        precondition(InstallerVersionOrdering.isNewer(a, than: c), "ordering is not transitive: \(a), \(b), \(c)")
                    }
                }
            }
        }
        print("PASS: installer version ordering covers beta revisions, previews, stable releases, malformed tags, and ordering properties")
    }
}
