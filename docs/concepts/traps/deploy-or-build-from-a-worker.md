# Deploying the site, or building the app, from a Worker

**Looks right:** a change to `site/src/page.html` passes the verify-app skill, so the Worker runs `wrangler deploy`, or `bunx @zabaca/zbc apply` in `deploy/`, to "ship it". Or a Worker meets a Swift change and runs `swift build` or `make build` to check it.

**Why it isn't:** varnick.com deploys only when a maintainer runs `zbc apply production varnick-site` in `deploy/`. The deploy token there is sops-encrypted to the maintainers' age keys, and a deploy replaces the live page at once (`site/README.md`). A ticket never deploys and never reads or re-encrypts `deploy/` secrets. Applying from CI is the maintainers' decision too (same file, "Option: apply from CI"). The Swift app has no Linux build: plain `swift build` lacks the codesigning and the `mlx.metallib` even on a Mac, and a Worker has no Swift at all (`docs/concepts/code/linux-workers.md`).

**Instead:** verify the site with `wrangler dev` (the verify-app skill) and stop at the PR. For a Swift change, state in the PR that it is unverified on Linux and needs `make build` and a check by hand on a Mac.
