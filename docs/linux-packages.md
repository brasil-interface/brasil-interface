# An apt and dnf repository for `brasili`

A proposal, not built. Checked on 2026-12-29.

**Today:** each release has a `.deb` and an `.rpm` for amd64 and arm64, and CI installs them with `apt` and `dnf` on Debian, Ubuntu and Fedora. The user downloads the file by hand, so `apt upgrade` and `dnf upgrade` never see a new version. Only a repository fixes that.

**Recommendation:** a static, signed repository on GitHub Pages, in its own repository `brasil-interface/linux-packages`, filled by one release job. It is how `homebrew-tap` works already: one more repository, one more deploy key, and no new account.

## Options

| Option | For | Against |
|---|---|---|
| **GitHub Pages** | No new account or bill. Same deploy key pattern as the Homebrew tap. Serves the files the release already built | We hold a signing key. A site may have [1 GB and a soft 100 GB of traffic a month](https://docs.github.com/en/pages/getting-started-with-github-pages/github-pages-limits) |
| Cloudflare R2 | [10 GB free, traffic free](https://developers.cloudflare.com/r2/pricing/). Cloudflare [documents this use](https://blog.cloudflare.com/using-cloudflare-r2-as-an-apt-yum-repository) | The same signing key, plus a Cloudflare token and a bucket to look after |
| Cloudsmith | It signs and makes the index. [Free for open source](https://docs.cloudsmith.com/open-source-hosting-policy), 50 GB stored and 200 GB of traffic a month | A new account and a token to protect. Asks for attribution. The plan's terms can change |
| Launchpad PPA (Ubuntu) and COPR (Fedora) | Known to users of each system | Two services, each building from source. Launchpad builds [have no network](https://bugs.launchpad.net/launchpad/+bug/1812282), so every crate must be vendored. No Debian |
| openSUSE Build Service | One service for Debian and Ubuntu, and [it signs](https://en.opensuse.org/openSUSE:Build_Service_Signer) | Another build recipe for each format, on another service. Not tried |

The last two rebuild the tool, so users would get a different binary from the one that CI tested and attested.

One release is about 25 MB, so 1 GB holds about 40. Keep the last 10 on the site: every version stays on the GitHub releases page. Move to R2 if traffic gets near the limit. With our own domain in the address, users change nothing.

## What it needs

| What | Who | Note |
|---|---|---|
| Public repository `brasil-interface/linux-packages`, with Pages on | Pietro | |
| DNS record `packages.brasil-interface.com.br` to Pages | Pietro | Set it before the first user, since the address goes into each user's config |
| Deploy key with write access to that repository only, as a secret of the environment `release` | Pietro | The `add_key` function in [ci-security.md](ci-security.md), section 6, makes one |
| A GPG key for this repository only, with an offline backup and a revocation certificate, as a secret of the environment `release` | Pietro | Not the Maven Central key: a leak or a change of one must not touch the other. Sign with SHA-256 or stronger, since Debian refuses SHA-1 |
| One job in `release.yml`, after publish-github | A pull request | See below |

If the signing key is lost, every user must install a new one by hand. That is the real cost of this option.

## The job

1. Take the `.deb` and `.rpm` files from the run's `cli-dist` artifact, as publish-homebrew does. Do not build anything.
2. Add them to the site, drop versions older than the last 10, and make the indexes with `reprepro` or `apt-ftparchive` (apt) and `createrepo_c` (dnf), pinned by `flake.lock`.
3. Sign the indexes: `InRelease` for apt, `repomd.xml.asc` for dnf. Each index holds the SHA-256 of its packages, so the packages need no signature of their own. The dnf config then sets `repo_gpgcheck=1` and `gpgcheck=0`.
4. Push with the deploy key. It runs last and no other job waits for it, so a failure here cannot stop another package.
5. In the install check after the release, add the repository in clean Debian, Ubuntu and Fedora containers and install from it.

Only then do the install pages show the `apt` and `dnf` repository commands.
